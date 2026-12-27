# transcript-lines.pl <what> <transcript> — the records of a session transcript that
# intercom-common.sh asks for, read from the end they lie at.
#
#   first-start      the first session-start line of the intercom hook
#   last-start       the last one
#   last-start-vdx   the last one that names a vdx host
#   last-hq          the last hook record of a start that says it is the project's HQ session
#   last-topic       the last hook record that tells a focused session its topic
#   last-typed       "<timestamp><US><1: no other before it><US><1: it is /vdm:intercom>" of
#                    the last turn marked human
#   human            every line with "human" in it: the whole transcript, once
#
# Exit 0: read, and printed what there is, which may be nothing. Any other code, no perl
# included: the caller falls back to its grep pipeline, which is the rule itself. This
# file is only a cheaper way to the same line; tests/intercom-transcript.test.sh holds
# every answer to that pipeline's (docs/tasks/intercom-transcript-reads, DL #2).
#
# Why: a transcript is read on every `check` and `send`, for sessions of the last hours,
# and macOS's own grep spends about 10 s of processor time on a gigabyte. A record from the
# end lay within 13 MB of it in every transcript over 90 MB (12 files, 2026-12-27).
#
# Bytes throughout, no `use utf8`: a block may begin in the middle of a character. Reads
# go through sysread alone, so the test can count them.
use strict;
use warnings;

my ($what, $path) = @ARGV;

my $is_start = sub {
    index($_[0], '"type":"hook_success"') >= 0
        && $_[0] =~ /(?:🪪 You are|INCOMPLETE for) `[^`]*` on `/;
};
my $is_start_vdx = sub {
    index($_[0], '"type":"hook_success"') >= 0
        && $_[0] =~ /(?:🪪 You are|INCOMPLETE for) `[^`]*` on `[^`]*` \(vdx `/;
};
# By this plugin's line or by vdx's: before vdm 2.122.0 only vdx said it of every one.
my $is_hq = sub { $_[0] =~ /🧷 This HQ session|· this is the project's HQ session/ };
my $is_topic = sub { $_[0] =~ /the topic of this focused session is «|Focused session on «/ };
my $is_human = sub {
    for my $not ('"isCompactSummary":true', '"isMeta":true', '"isSidechain":true') {
        return 0 if index($_[0], $not) >= 0;
    }
    return 1 if index($_[0], '"turnOrigin":"human"') >= 0;
    return index($_[0], '"origin":{"kind":"human"}') >= 0 && index($_[0], '"commandMode":"prompt"') >= 0;
};

# what => [from the end, how many, strings one of which a line must hold, the rest of the rule]
my $hook = ['"hookEvent":"SessionStart"'];
my %rule = (
    'first-start'    => [0, 1, $hook, $is_start],
    'last-start'     => [1, 1, $hook, $is_start],
    'last-start-vdx' => [1, 1, $hook, $is_start_vdx],
    'last-hq'        => [1, 1, $hook, $is_hq],
    'last-topic'     => [1, 1, ['"hook_additional_context"'], $is_topic],
    'last-typed'     => [1, 2, ['"turnOrigin":"human"', '"type":"queued_command"'], $is_human],
    'human'          => [0, 9**9, ['"human"'], sub { 1 }],
);
exit 2 unless defined $path && $rule{ $what // '' };
my ($from_end, $want, $needles, $holds) = @{ $rule{$what} };

# :raw — PERL_UNICODE of the caller's environment may ask for another default.
open my $fh, '<:raw', $path or exit 1;
binmode STDOUT, ':raw';
my $size = -s $fh;    # what is written after this moment is the next call's

# The bytes [$at, $at + $n). A file cut short under the read gives fewer.
sub bytes_at {
    my ($at, $n) = @_;
    my $got = '';
    sysseek $fh, $at, 0 or exit 1;
    while (length $got < $n) {
        my $r = sysread $fh, $got, $n - length $got, length $got;
        exit 1 unless defined $r;
        last unless $r;
    }
    return $got;
}

my @found;

# The lines of $_[0] that hold, in the order of the search, until there are enough.
sub take_from {
    my %line;    # where it begins => its length
    for my $needle (@$needles) {
        my $p = 0;
        while (($p = index $_[0], $needle, $p) >= 0) {
            my $b = $p ? rindex($_[0], "\n", $p) + 1 : 0;
            my $e = index $_[0], "\n", $p;
            $e = length $_[0] if $e < 0;
            $line{$b} = $e - $b;
            $p = $e;
        }
    }
    my @at = sort { $a <=> $b } keys %line;
    @at = reverse @at if $from_end;
    for my $b (@at) {
        my $l = substr $_[0], $b, $line{$b};
        push @found, $l if $holds->($l);
        return 1 if @found >= $want;
    }
    return 0;
}

# Whole lines only: the piece of a line a block cuts off waits for the block that has the
# rest. Blocks grow, so what is read is at most about twice the way to the line, and a line
# of many megabytes is put together from few pieces.
my ($block, $most, $piece) = (1 << 16, 1 << 23, '');
if ($from_end) {
    my $end = $size;
    while ($end > 0) {
        my $n = $block < $end ? $block : $end;
        $end -= $n;
        my $buf = bytes_at($end, $n) . $piece;
        $piece = '';
        if ($end > 0) {
            my $nl = index $buf, "\n";
            if ($nl < 0) { $piece = $buf; $buf = '' }
            else         { $piece = substr $buf, 0, $nl + 1, '' }
        }
        last if take_from($buf);
        $block *= 2 if $block < $most;
    }
}
else {
    my $at = 0;
    while ($at < $size) {
        my $n = $block < $size - $at ? $block : $size - $at;
        my $buf = bytes_at($at, $n);
        last if $buf eq '';
        $at += $n;
        $buf = $piece . $buf;
        $piece = '';
        if ($at < $size) {
            my $nl = rindex $buf, "\n";
            if ($nl < 0) { $piece = $buf; $buf = '' }
            else         { $piece = substr $buf, $nl + 1, length($buf) - $nl - 1, '' }
        }
        last if take_from($buf);
        $block *= 2 if $block < $most;
    }
}
exit 0 unless @found;

if ($what eq 'last-typed') {
    my @ts = $found[0] =~ /"timestamp":"([^"]*)"/g;
    printf "%s\037%d\037%d\n", @ts ? $ts[-1] : '', @found < 2,
        index($found[0], '<command-name>/vdm:intercom</command-name>') >= 0;
}
else {
    print "$_\n" for @found;
}
