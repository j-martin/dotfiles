# Loads the media sessions library given as the first argument and prints the media sessions as JSON, see
# `media-sessions.m`: perl is a platform binary, which MediaRemote answers.
use strict;
use warnings;
use DynaLoader;

my $library = shift @ARGV or die "Usage: media-sessions.pl <media-sessions.dylib>\n";
my $handle = DynaLoader::dl_load_file($library, 0) or die "Could not load $library: " . DynaLoader::dl_error() . "\n";
my $symbol = DynaLoader::dl_find_symbol($handle, "media_sessions_list") or die "No media_sessions_list in $library\n";
DynaLoader::dl_install_xsub("main::media_sessions_list", $symbol);
media_sessions_list();
