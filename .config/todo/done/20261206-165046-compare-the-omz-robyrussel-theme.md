---
type: shell
---

compare the omz robbyrussell theme prompt with the current one. I think something is off color/boldness wise

## Done

The difference was boldness: robbyrussell's arrow is bold and its cyan folder inherits it (`$fg[cyan]` sets no weight), so the theme shows the folder and the `git:(` bold. Inside Herdr, `_herdr_prompt` splits the prompt and the line above the `$` started at the folder, without the arrow's bold, so the folder was plain cyan. It now starts with `%B`: the rendered escapes match the theme's (`\e[1m\e[36m` folder, `\e[01;34mgit:(` branch), the exit code after it staying plain.
