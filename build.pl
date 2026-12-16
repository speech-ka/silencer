#!/usr/bin/env perl
use strict;
use warnings;

sub project_version {
    open my $project, '<', 'gleam.toml' or die "gleam.toml: $!\n";
    while (<$project>) {
        return $1 if /^version\s*=\s*"([^"]+)"/;
    }
    die "Missing version in gleam.toml\n";
}

my $version = $ARGV[0] // project_version();
my $repository = 'https://github.com/speech-ka/silencer';
my $download = "$repository/releases/latest/download/silencer.user.js";
my @hosts = qw(
    boards.4chan.org sys.4chan.org 4chan.org www.4chan.org
    i.4cdn.org is.4chan.org is2.4chan.org
    erischan.org www.erischan.org
    fufufu.moe
    kakashinenpo.com www.kakashinenpo.com
    kissu.moe www.kissu.moe original.kissu.moe
    lainchan.org www.lainchan.org
    merorin.com
    ota-ch.com www.ota-ch.com
    ponyville.us www.ponyville.us
    smuglo.li notso.smuglo.li smugloli.net smug.nepu.moe
    sportschan.org www.sportschan.org
    sushigirl.us www.sushigirl.us
    tvch.moe
);
my $header = join "\n", map { "// $_" } (
    '==UserScript==',
    '@name         Silencer',
    '@namespace    ' . $repository,
    '@version      ' . $version,
    '@description  Hide things',
    '@homepageURL  ' . $repository,
    '@updateURL    ' . $download,
    '@downloadURL  ' . $download,
    (map { '@include      ' . "https://$_/*" } @hosts),
    (map { '@match        ' . "https://$_/*" } @hosts, qw(*.4chan.org *.4cdn.org boards.4channel.org)),
    '@exclude      https://www.4chan.org/advertise',
    '@exclude      https://www.4chan.org/advertise?*',
    '@exclude      https://www.4chan.org/donate',
    '@exclude      https://www.4chan.org/donate?*',
    '@include      /^https?:\/\/[^/]+\/[\w-]+\/(?:thread\/\d+|res\/\d+\.html)(?:[/?#].*)?$/',
    '@grant        GM_getValue',
    '@grant        GM_setValue',
    '@grant        GM_xmlhttpRequest',
    '@connect      i.4cdn.org',
    '@connect      cdn.jsdelivr.net',
    '@connect      huggingface.co',
    '@connect      hf.co',
    '@connect      github.com',
    '@connect      githubusercontent.com',
    '@run-at       document-idle',
    '@noframes',
    '==/UserScript==',
);

system('gleam', 'build', '--warnings-as-errors') == 0 or die "Gleam build failed\n";

my $runtime = 'build/ort-1.31.1.mjs';
unless (-f $runtime) {
    system('curl', '-fsSL', '-o', "$runtime.part",
        'https://cdn.jsdelivr.net/npm/onnxruntime-web@1.31.1/dist/ort.wasm.bundle.min.mjs') == 0
        or die "ONNX Runtime download failed\n";
    open my $check, '|-', 'sha256sum', '--check', '-' or die "$!\n";
    print $check "51bd7168175767324ab0acfcfc4ca94a096a3826e3ebac9ccc4f195eb865f8dd  $runtime.part\n";
    close $check or die "Incorrect runtime checksum\n";
    rename "$runtime.part", $runtime or die "$!\n";
}

open my $bundle, '|-', 'npx', '--yes', 'esbuild@0.28.2', '--bundle',
    "--alias:onnxruntime-web/wasm=./$runtime", '--define:import.meta.url=undefined',
    '--minify', '--legal-comments=none', "--banner:js=$header",
    '--outfile=build/silencer.user.js' or die "npx: $!\n";
print {$bundle} 'import { main } from "./build/dev/javascript/silencer/silencer.mjs"; main()';
close $bundle or die "esbuild failed\n";
