#!/usr/bin/perl
# Hosts MentraBridge, which reads the system Now Playing state. mediaremoted answers that query for
# /usr/bin/perl but not for Mentra, so Mentra runs
#
#   /usr/bin/perl mentra-nowplaying.pl <path to MentraBridge.framework/MentraBridge>
#
# and reads one JSON object per line from stdout. MentraBridge/MentraBridge.m lists the fields.
use strict;
use warnings;
use DynaLoader;

my $binary = shift @ARGV or die "usage: $0 <path to MentraBridge.framework/MentraBridge>\n";
my $library = DynaLoader::dl_load_file($binary, 0)
    or die "cannot load $binary: " . DynaLoader::dl_error() . "\n";
my $stream = DynaLoader::dl_find_symbol($library, 'mentra_bridge_stream')
    or die "$binary has no mentra_bridge_stream\n";
DynaLoader::dl_install_xsub('main::stream', $stream);
stream();
