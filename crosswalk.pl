#!/usr/bin/env perl
use strict;
use warnings;
use Time::Local qw(timegm_modern);
use JSON::PP;

sub day {
    my ($s) = @_;
    $s =~ /\A(\d{4})-(\d{2})-(\d{2})\z/ or die "invalid date '$s'\n";
    my ($y,$m,$d) = ($1,$2,$3);
    die "invalid year '$s'\n" if $y < 1900;
    my $t = eval { timegm_modern(0,0,0,$d,$m-1,$y) };
    die "invalid date '$s'\n" if $@;
    my @g = gmtime($t);
    die "invalid date '$s'\n" if $g[3] != $d || $g[4]+1 != $m || $g[5]+1900 != $y;
    return $t / 86400;
}
sub line {
    my ($fh) = @_;
    my $s = <$fh>;
    $s =~ s/\r?\n\z// if defined $s;
    return $s;
}
sub audit {
    die "usage: perl crosswalk.pl FILE.tsv AS_OF MAX_REVIEW_AGE_DAYS\n" unless @_ == 3;
    my ($path,$date,$age) = @_;
    my $as_of = day($date);
    die "MAX_REVIEW_AGE_DAYS must be 0..36500\n" unless $age =~ /\A[0-9]{1,5}\z/ && $age <= 36500;
    open my $in,'<:raw',$path or die "cannot open '$path': $!\n";
    die "expected source_id, target_id, valid_from, valid_until, reviewed_on (tab-separated)\n"
        unless (line($in) // '') eq join "\t", qw(source_id target_id valid_from valid_until reviewed_on);
    my (@rows,@findings,%by_source,%by_target);
    while (defined (my $s = line($in))) {
        my $row = @rows + 2;
        my @v=split /\t/,$s,-1;
        die "line $row: expected five columns\n" unless @v == 5;
        my ($src,$dst,$start,$end,$review)=@v;
        for ($src,$dst) { die "line $row: invalid identifier\n" unless /\A[A-Za-z0-9][A-Za-z0-9._:\/-]{0,127}\z/ }
        my ($a,$b,$r);
        eval {
            $a=day($start);
            $b=$end eq '' ? 10_000_000 : day($end);
            $r=day($review) if $review ne '';
            die "valid_until must be after valid_from\n" if $a >= $b;
            die "reviewed_on cannot be after AS_OF\n" if defined($r) && $r > $as_of;
            1;
        } or die "line $row: $@";
        my $v={ row=>$row, src=>$src, dst=>$dst, start=>$a, end=>$b };
        push @rows,$v;
        push @{$by_source{$src}},$v;
        push @{$by_target{$dst}},$v;
        if ($a <= $as_of && $as_of < $b) {
            if (!defined($r)) { push @findings,{type=>'missing_review',rows=>[$row]} }
            elsif ($as_of-$r > $age) { push @findings,{type=>'stale_review',rows=>[$row],age_days=>$as_of-$r} }
        }
    }
    die "error closing input: $!\n" unless close $in;
    for my $pair ([\%by_source,'source_id','dst','source_collision'],[\%by_target,'target_id','src','many_to_one']) {
        my ($index,$key,$other,$type) = @$pair;
        for my $id (sort keys %$index) {
            my @active;
            for my $v (sort { $a->{start}<=>$b->{start} || $a->{row}<=>$b->{row} } @{$index->{$id}}) {
                @active = grep { $_->{end} > $v->{start} } @active;
                for my $p (@active) {
                    my $label = $type;
                    if ($p->{$other} eq $v->{$other}) {
                        next unless $key eq 'source_id';
                        $label = 'overlapping_duplicate';
                    }
                    my $end = $p->{end} < $v->{end} ? $p->{end} : $v->{end};
                    my @when = gmtime($v->{start} * 86400);
                    my @until = $end == 10_000_000 ? () : gmtime($end * 86400);
                    push @findings,{type=>$label, $key=>$id, rows=>[sort {$a<=>$b} ($p->{row},$v->{row})],
                        overlap_from=>sprintf('%04d-%02d-%02d',$when[5]+1900,$when[4]+1,$when[3]),
                        overlap_until=>@until ? sprintf('%04d-%02d-%02d',$until[5]+1900,$until[4]+1,$until[3]) : undef};
                }
                push @active,$v;
            }
        }
    }
    @findings=sort { $a->{rows}[0]<=>$b->{rows}[0] || $a->{type} cmp $b->{type} ||
        ($a->{rows}[1] // 0)<=>($b->{rows}[1] // 0) } @findings;
    print JSON::PP->new->canonical->pretty->encode({as_of=>$date,rows_checked=>scalar @rows,findings=>\@findings});
    return @findings ? 1 : 0;
}
my $exit = eval { audit(@ARGV) };
if ($@) { print STDERR "error: $@"; exit 2; }
exit $exit;
