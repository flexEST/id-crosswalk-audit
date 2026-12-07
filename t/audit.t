use strict;
use warnings;
use File::Temp qw(tempfile);
use IPC::Open3;
use Symbol qw(gensym);
use JSON::PP;
use Test::More;
my $header="source_id\ttarget_id\tvalid_from\tvalid_until\treviewed_on\n";
sub run {
    my ($rows,$as_of,$age)=@_;
    my ($fh,$path)=tempfile(UNLINK=>1);
    print {$fh} "$header$rows";
    close $fh;
    my $err=gensym;
    my $pid=open3(undef,my $out,$err,$^X,'crosswalk.pl',$path,$as_of // '2026-07-02',$age // '10');
    my ($msg,$error)=do { local $/; (scalar <$out> // '',scalar <$err> // '') };
    waitpid($pid,0);
    return ($? >> 8,length($msg) ? decode_json($msg) : undef,$error,$msg);
}
my ($rc,$report)=run("A\tX\t2026-06-01\t2026-07-02\t\nA\tY\t2026-07-02\t\t2026-06-22\nB\tX\t2026-07-02\t\t2026-07-02\n");
is($rc,0,'half-open adjacent periods do not conflict');
is_deeply($report->{findings},[],'age equal to threshold passes; expired missing review ignored');
($rc,$report)=run("A\tX\t2026-06-01\t\t2026-07-02\nA\tX\t2026-06-01\t\t2026-07-02\n");
is($rc,1,'duplicate active mappings fail');
is_deeply([map {$_->{type}} @{$report->{findings}}],['overlapping_duplicate'],'duplicate pair reported once');
is($report->{findings}[0]{overlap_until},undef,'open-ended overlap has null end');
($rc,$report)=run("A\tX\t2026-06-01\t2026-07-01\t\nA\tY\t2026-06-20\t\t2026-06-21\nB\tY\t2026-06-22\t\t\n");
is($rc,1,'distinct conflicts and old reviews fail');
is_deeply([map {$_->{type}} @{$report->{findings}}],[qw(source_collision many_to_one stale_review missing_review)],'historical and active findings distinguished');
is($report->{findings}[0]{overlap_until},'2026-07-01','intersection reflects earlier end');
is($report->{findings}[2]{age_days},11,'review age reported');
for my $row ("A\tX\t2026-02-29\t\t\n","A\tX\t2026-07-02\t2026-07-02\t\n","A\tX\t2026-07-02\t\t2026-07-03\n","A\tX\t2026-07-02\t\n") {
   my ($status,$json,$error)=run($row);
   is($status,2,'invalid row distinguished from policy finding');
   like($error,qr/line 2:/,'diagnostic pinpoints row');
   ok(!defined $json,'validation failure emits no partial report');
}
($rc,$report)=run("001\tX\t2024-02-29\t\t2026-07-02\r\n1\tY\t2026-07-02\t\t2026-07-02\r\n");
is($rc,0,'CRLF and valid leap day supported; leading zeros preserved');
done_testing;
