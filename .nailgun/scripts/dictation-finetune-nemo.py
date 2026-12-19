#!/usr/bin/env python3
# /// script
# requires-python = ">=3.10,<3.13"
# dependencies = [
#   "lightning>=2.4",
#   "nemo_toolkit[asr]>=2.2",
#   "torch>=2.5,<2.9",
# ]
# ///
"""Fine-tune nvidia/parakeet-tdt-0.6b-v3 on a personal accent with NVIDIA NeMo.

Invoked by `nailgun dictation fine-tune`. Runs on CUDA GPUs (bf16-mixed) or falls back
to CPU (32-true) with a pure-PyTorch TDT forward-DP loss on macOS.
"""

from __future__ import annotations

import argparse
import json
import re
from pathlib import Path
from typing import Dict, List, Tuple

import lightning.pytorch as pl
import torch
import torch.nn.functional as F
from lightning.pytorch.callbacks import LearningRateMonitor, ModelCheckpoint
from omegaconf import open_dict

import nemo.collections.asr as nemo_asr


def _tdt_loss_torch(
    label_acts: torch.Tensor,
    duration_acts: torch.Tensor,
    labels: torch.Tensor,
    act_lens: torch.Tensor,
    label_lens: torch.Tensor,
    blank: int,
    durations: list[int],
    reduction: str,
    _fastemit_lambda: float,
    _clamp: float,
    sigma: float,
    _omega: float,
) -> torch.Tensor:
    """Pure-PyTorch Token-and-Duration Transducer (TDT) loss for non-CUDA hosts."""
    label_log_probs = F.log_softmax(label_acts.float(), dim=-1) - float(sigma)
    dur_log_probs = duration_acts.float()
    neg_inf = torch.tensor(-1e30, device=label_acts.device, dtype=torch.float32)

    batch_size = label_acts.size(0)
    costs = []
    has_zero_dur = 0 in durations
    zero_dur_idx = durations.index(0) if has_zero_dur else -1
    pos_durations = [(idx, d) for idx, d in enumerate(durations) if d > 0]

    for b in range(batch_size):
        t_len = int(act_lens[b].item())
        u_len = int(label_lens[b].item())
        y = labels[b, :u_len].long()

        lp_blank = label_log_probs[b, :t_len, : u_len + 1, blank]
        lp_emit = (
            label_log_probs[b, :t_len, :u_len, :]
            .gather(-1, y.view(1, u_len, 1).expand(t_len, u_len, 1))
            .squeeze(-1)
        )
        dp = dur_log_probs[b, :t_len, : u_len + 1, :]

        alpha: list[torch.Tensor | None] = [None] * (t_len + 1)
        init = neg_inf.expand(u_len + 1).clone()
        init[0] = 0.0
        alpha[0] = init

        for t in range(t_len):
            cur = alpha[t]
            if cur is None:
                continue

            if has_zero_dur and u_len > 0:
                emit_zero = lp_emit[t] + dp[t, :u_len, zero_dur_idx]
                updated = [cur[0]]
                for u in range(u_len):
                    updated.append(torch.logaddexp(cur[u + 1], updated[-1] + emit_zero[u]))
                cur = torch.stack(updated)

            for d_idx, d in pos_durations:
                next_t = t + d
                if next_t > t_len:
                    continue

                blank_cand = cur + lp_blank[t] + dp[t, :, d_idx]
                if u_len > 0:
                    emit_cand = cur[:u_len] + lp_emit[t] + dp[t, :u_len, d_idx]
                    emit_padded = torch.cat([neg_inf.unsqueeze(0), emit_cand], dim=0)
                    cand = torch.logaddexp(blank_cand, emit_padded)
                else:
                    cand = blank_cand

                prev = alpha[next_t]
                alpha[next_t] = cand if prev is None else torch.logaddexp(prev, cand)

        final_alpha = alpha[t_len]
        if final_alpha is None:
            raise RuntimeError(f"TDT forward DP produced empty terminal state for sample {b}.")
        costs.append(-final_alpha[u_len])

    cost_tensor = torch.stack(costs).to(dtype=label_acts.dtype)
    if reduction == "sum":
        return cost_tensor.sum().unsqueeze(-1)
    if reduction == "mean":
        return (cost_tensor.sum() / batch_size).unsqueeze(-1)
    return cost_tensor


def _patch_tdt_loss_for_cpu(model: nemo_asr.models.EncDecRNNTBPEModel) -> None:
    """Replace NeMo's CUDA-only TDT Numba kernel with a pure-PyTorch fallback."""
    for holder in (model, getattr(model, "joint", None)):
        loss_mod = getattr(holder, "loss", None)
        inner = getattr(loss_mod, "_loss", None)
        if inner is not None and hasattr(inner, "loss"):
            inner.loss = _tdt_loss_torch


def load_anchor_words(vocabulary_path: Path) -> List[str]:
    """Load recognition-time anchor words (entries without replacement) from a MacParakeet vocabulary JSON."""
    if not vocabulary_path.exists():
        return []
    data = json.loads(vocabulary_path.read_text(encoding="utf-8"))
    anchors: List[str] = []
    for entry in data.get("customWords", []):
        if entry.get("isEnabled", True) and not entry.get("replacement"):
            word = str(entry.get("word", "")).strip()
            if word:
                anchors.append(word)
    return anchors


def evaluate_wer(
    model: nemo_asr.models.EncDecRNNTBPEModel,
    manifest_path: Path,
    batch_size: int,
    target_words: List[str] | None = None,
) -> Tuple[float, Dict[str, Tuple[int, int]]]:
    """Compute WER and optional per-word recall on a NeMo JSONL manifest."""
    rows = [
        json.loads(line)
        for line in manifest_path.read_text(encoding="utf-8").splitlines()
        if line.strip()
    ]
    audio_paths = [row["audio_filepath"] for row in rows]
    references = [row["text"] for row in rows]

    model.eval()
    outputs = model.transcribe(audio=audio_paths, batch_size=batch_size)
    predictions = [out.text if hasattr(out, "text") else str(out) for out in outputs]

    from nemo.collections.asr.metrics.wer import word_error_rate

    wer = float(word_error_rate(hypotheses=predictions, references=references))
    recall: Dict[str, Tuple[int, int]] = {}
    for word in target_words or []:
        pattern = re.compile(rf"\b{re.escape(word)}\b", re.IGNORECASE)
        hits = 0
        total = 0
        for ref, pred in zip(references, predictions):
            ref_count = len(pattern.findall(ref))
            if ref_count > 0:
                total += ref_count
                hits += min(ref_count, len(pattern.findall(pred)))
        if total > 0:
            recall[word] = (hits, total)
    return wer, recall


def format_word_recall(recall: Dict[str, Tuple[int, int]]) -> str:
    """Format per-word recall counts for logging."""
    if not recall:
        return "none present in val split"
    return ", ".join(f"{word}: {hits}/{total}" for word, (hits, total) in recall.items())


def main() -> None:
    """Fine-tune Parakeet TDT v3 while keeping the stock tokenizer unchanged."""
    has_cuda = torch.cuda.is_available()
    parser = argparse.ArgumentParser(description="Fine-tune Parakeet TDT 0.6B v3 with NeMo.")
    parser.add_argument("--model-id", default="nvidia/parakeet-tdt-0.6b-v3")
    parser.add_argument("--train-manifest", type=Path, required=True)
    parser.add_argument("--val-manifest", type=Path, required=True)
    parser.add_argument("--output-dir", type=Path, required=True)
    parser.add_argument("--epochs", type=int, default=20 if has_cuda else 5)
    parser.add_argument("--batch-size", type=int, default=8 if has_cuda else 2)
    parser.add_argument("--lr", type=float, default=3e-5)
    parser.add_argument("--warmup-ratio", type=float, default=0.1)
    parser.add_argument("--seed", type=int, default=7)
    parser.add_argument(
        "--vocabulary",
        type=Path,
        default=Path.home() / ".config/macparakeet/vocabulary.json",
        help="Optional MacParakeet vocabulary JSON used to report per-word recall.",
    )
    parser.add_argument("--eval-only", action="store_true", help="Evaluate baseline WER and exit.")
    args = parser.parse_args()

    pl.seed_everything(args.seed, workers=True)
    args.output_dir.mkdir(parents=True, exist_ok=True)
    target_words = load_anchor_words(args.vocabulary)

    print(f"Loading pretrained model: {args.model_id} (accelerator: {'cuda' if has_cuda else 'cpu'})")
    model = nemo_asr.models.EncDecRNNTBPEModel.from_pretrained(model_name=args.model_id)
    if not has_cuda:
        _patch_tdt_loss_for_cpu(model)

    baseline_wer, baseline_recall = evaluate_wer(
        model, args.val_manifest, batch_size=args.batch_size, target_words=target_words
    )
    print(f"Baseline val WER: {baseline_wer * 100:.2f}% | target-word recall: {format_word_recall(baseline_recall)}")
    if args.eval_only:
        return

    num_workers = 4 if has_cuda else 0
    with open_dict(model.cfg):
        model.cfg.train_ds = {
            "manifest_filepath": str(args.train_manifest.resolve()),
            "sample_rate": 16000,
            "batch_size": args.batch_size,
            "shuffle": True,
            "num_workers": num_workers,
            "pin_memory": has_cuda,
            "use_start_end_token": False,
            "trim_silence": False,
            "max_duration": 15.0,
            "min_duration": 0.5,
            "is_tarred": False,
            "use_lhotse": False,
        }
        model.cfg.validation_ds = {
            "manifest_filepath": str(args.val_manifest.resolve()),
            "sample_rate": 16000,
            "batch_size": args.batch_size,
            "shuffle": False,
            "num_workers": num_workers,
            "pin_memory": has_cuda,
            "use_start_end_token": False,
            "use_lhotse": False,
        }

        model.cfg.optim.name = "adamw"
        model.cfg.optim.lr = args.lr
        model.cfg.optim.weight_decay = 1e-3
        model.cfg.optim.sched.name = "CosineAnnealing"
        model.cfg.optim.sched.warmup_ratio = args.warmup_ratio
        model.cfg.optim.sched.warmup_steps = None
        model.cfg.optim.sched.min_lr = args.lr * 0.1

    model.setup_training_data(model.cfg.train_ds)
    model.setup_validation_data(model.cfg.validation_ds)
    model.setup_optimization(model.cfg.optim)

    checkpoint_cb = ModelCheckpoint(
        dirpath=str(args.output_dir / "checkpoints"),
        filename="parakeet-accent-{epoch:02d}-{val_wer:.4f}",
        monitor="val_wer",
        mode="min",
        save_top_k=1,
        save_last=True,
    )

    if has_cuda:
        precision = "bf16-mixed" if torch.cuda.is_bf16_supported() else "16-mixed"
    else:
        precision = "32-true"

    trainer = pl.Trainer(
        accelerator="gpu" if has_cuda else "cpu",
        devices=1,
        max_epochs=args.epochs,
        precision=precision,
        accumulate_grad_batches=2 if has_cuda else 1,
        gradient_clip_val=1.0,
        log_every_n_steps=1,
        default_root_dir=str(args.output_dir),
        callbacks=[checkpoint_cb, LearningRateMonitor(logging_interval="step")],
    )

    trainer.fit(model)

    best_ckpt = checkpoint_cb.best_model_path
    best_score = checkpoint_cb.best_model_score
    final_wer, final_recall = evaluate_wer(
        model, args.val_manifest, batch_size=args.batch_size, target_words=target_words
    )
    if best_ckpt and best_score is not None and final_wer > float(best_score.item()):
        print(f"Final epoch regressed val WER ({final_wer * 100:.2f}%); reloading best checkpoint: {best_ckpt}")
        ckpt = torch.load(best_ckpt, map_location="cpu", weights_only=False)
        model.load_state_dict(ckpt["state_dict"], strict=True)
        final_wer, final_recall = evaluate_wer(
            model, args.val_manifest, batch_size=args.batch_size, target_words=target_words
        )
    print(
        f"Fine-tuned val WER: {final_wer * 100:.2f}% (baseline was {baseline_wer * 100:.2f}%) | "
        f"target-word recall: {format_word_recall(final_recall)}"
    )

    export_path = args.output_dir / "parakeet-tdt-0.6b-v3-accent.nemo"
    model.save_to(str(export_path))
    print(f"Saved fine-tuned NeMo archive -> {export_path}")


if __name__ == "__main__":
    main()
