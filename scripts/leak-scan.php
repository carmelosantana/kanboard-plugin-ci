<?php
/**
 * leak-scan.php <dir> — scan a release's ship set (the unpacked zip) for things that must not ship: absolute home
 * paths, private keys, API tokens, claude.ai artifact links, dotenv files, and any literal listed in the file
 * LEAK_DENY_FILE names (one per line: your LAN hosts and addresses, board names; # starts a comment). Prints one line
 * per finding ("<path>:<line>: <rule>: <excerpt>", secrets masked) and exits 1 if there are any.
 * Used by scripts/release-preflight.sh. Generic private addresses and .lan names are not rules: READMEs use them
 * as examples ("http://192.168.1.10:32400"), so only the hosts you list fail.
 */

declare(strict_types=1);

$dir = $argv[1] ?? '';
if ($dir === '' || !is_dir($dir)) {
    fwrite(STDERR, "usage: php leak-scan.php <dir>\n");
    exit(2);
}

const RULES = [
    'home path'     => '#(?<![A-Za-z0-9_.-])/(?:home|Users)/[A-Za-z_][A-Za-z0-9_.-]*/#',
    'private key'   => '/-----BEGIN [A-Z ]*PRIVATE KEY-----/',
    'token'         => '/\b(?:gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,}|sk-(?:ant-|proj-)?[A-Za-z0-9_-]{24,}|xox[abprs]-[A-Za-z0-9-]{10,}|AKIA[0-9A-Z]{16})\b/',
    'artifact link' => '#claude\.ai/(?:code/)?artifact/[A-Za-z0-9-]+#',
];
const DOTENV = '/(^|\/)(\.env(\..*)?|[^\/]*\.env)$/';

$deny = [];
$denyFile = getenv('LEAK_DENY_FILE') ?: '';
if ($denyFile !== '') {
    if (!is_readable($denyFile)) {
        fwrite(STDERR, "leak-scan: LEAK_DENY_FILE $denyFile is not readable\n");
        exit(2);
    }
    foreach (file($denyFile, FILE_IGNORE_NEW_LINES) as $entry) {
        $entry = trim(preg_replace('/#.*/', '', $entry));
        if ($entry !== '') {
            $deny[] = $entry;
        }
    }
}

$findings = 0;
$it = new RecursiveIteratorIterator(new RecursiveDirectoryIterator($dir, FilesystemIterator::SKIP_DOTS));
foreach ($it as $file) {
    $rel = substr($file->getPathname(), strlen(rtrim($dir, '/')) + 1);
    if (preg_match(DOTENV, $rel)) {
        echo "$rel: dotenv file\n";
        $findings++;
        continue;
    }
    if (!$file->isFile() || $file->getSize() > 5_000_000) {
        continue;
    }
    $text = (string) file_get_contents($file->getPathname());
    if (str_contains(substr($text, 0, 8000), "\0")) {
        continue; // binary
    }
    foreach (explode("\n", $text) as $i => $line) {
        foreach (RULES as $rule => $re) {
            if (preg_match($re, $line, $m)) {
                $shown = in_array($rule, ['token', 'private key'], true) ? substr($m[0], 0, 6) . '…' : $m[0];
                printf("%s:%d: %s: %s\n", $rel, $i + 1, $rule, $shown);
                $findings++;
            }
        }
        foreach ($deny as $literal) {
            if (stripos($line, $literal) !== false) {
                printf("%s:%d: denied literal: %s\n", $rel, $i + 1, $literal);
                $findings++;
            }
        }
    }
}
exit($findings > 0 ? 1 : 0);
