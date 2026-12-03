#!/usr/bin/env perl

# Regression test: the ancestors page (people.json) showed "n?e" instead of
#	"née".  as_string({ nee => 1 }) adds "née", which is a wide string since
#	ged2site has "use utf8", and it was written to people.json as a bare
#	Latin-1 byte (0xE9), which isn't valid in a page served as UTF-8.
#	Names in people.json must be in HTML entities, as on the rest of the site.
# Also: the ancestors page showed everyone without a date of death as living.
#	people.json now has an "alive" flag from is_alive(), which knows other
#	signs of death: a DEAT record with no date, a burial, a cremation, or a
#	birth more than ASSUME_NOT_LIVING years ago.

use strict;
use warnings;
use File::Temp qw(tempfile tempdir);
use FindBin;
use IPC::Run qw(run);
use JSON::MaybeXS;
use Test::More;

# Run ged2site in a directory of our own, since it removes and recreates
#	static-site/ and dynamic-site/databases in the current directory
my $ged2site = "$FindBin::Bin/../ged2site";
my $workdir = tempdir(CLEANUP => 1);
mkdir("$workdir/dynamic-site") or BAIL_OUT("$workdir/dynamic-site: $!");
chdir($workdir) or BAIL_OUT("$workdir: $!");

# Leave the work directory so that it can be removed
END { chdir('/') }

# The home person's mother has a maiden name, so is shown with "née", and
#	her given name and maiden name have accents of their own
my ($fh, $gedfile) = tempfile(SUFFIX => '.ged', UNLINK => 1);
print $fh <<'END';
0 HEAD
1 SOUR ged2site
1 GEDC
2 VERS 5.5
1 CHAR UTF-8
0 @I1@ INDI
1 NAME Paul /Dupont/
1 SEX M
1 BIRT
2 DATE 1 JAN 1900
2 PLAC Paris, France
1 DEAT
2 DATE 1 JAN 1970
2 PLAC Paris, France
1 FAMC @F1@
0 @I2@ INDI
1 NAME Jean /Dupont/
1 SEX M
1 BIRT
2 DATE 1 JAN 1870
2 PLAC Paris, France
1 DEAT
2 DATE 1 JAN 1940
2 PLAC Paris, France
1 FAMS @F1@
1 FAMC @F2@
0 @I3@ INDI
1 NAME Zoë /Müller/
1 SEX F
1 BIRT
2 DATE 1 JAN 1872
2 PLAC Paris, France
1 DEAT
2 DATE 1 JAN 1945
2 PLAC Paris, France
1 FAMS @F1@
0 @F1@ FAM
1 HUSB @I2@
1 WIFE @I3@
1 MARR
2 DATE 1 JUN 1895
1 CHIL @I1@
0 @I4@ INDI
1 NAME Louis /Dupont/
1 SEX M
1 BIRT
2 DATE 1 JAN 1910
1 BURI
2 PLAC Paris, France
1 FAMS @F2@
1 FAMC @F3@
0 @I5@ INDI
1 NAME Marie /Blanc/
1 SEX F
1 BIRT
2 DATE 1 JAN 1910
1 CREM
2 PLAC Paris, France
1 FAMS @F2@
0 @F2@ FAM
1 HUSB @I4@
1 WIFE @I5@
1 CHIL @I2@
0 @I6@ INDI
1 NAME Pierre /Dupont/
1 SEX M
1 DEAT Y
1 FAMS @F3@
0 @I7@ INDI
1 NAME Anne /Roux/
1 SEX F
1 BIRT
2 DATE 1 JAN 1800
1 FAMS @F3@
0 @F3@ FAM
1 HUSB @I6@
1 WIFE @I7@
1 CHIL @I4@
0 TRLR
END
close($fh);

my ($out, $err);
run([ $^X, $ged2site, '-h', 'Paul Dupont', $gedfile ], \undef, \$out, \$err);
is($? >> 8, 0, 'ged2site runs') or diag($err);

open(my $in, '<:raw', 'dynamic-site/databases/people.json') or BAIL_OUT("people.json: $!");
my $json = do { local $/; <$in> };
close($in);

unlike($json, qr/[^\x00-\x7F]/, 'people.json is plain ASCII');

my $tree = JSON::MaybeXS::decode_json($json);
my ($mother) = grep { $_->{'id'} eq 'I3' } @{$tree->{'parents'} // []};
ok(defined($mother), 'the mother is in the tree') or diag($json);
like($mother->{'name'}, qr/n&eacute;e/, 'née is an entity') or diag($mother->{'name'});
like($mother->{'name'}, qr/Zo&euml;/, 'and so is the accent in the given name');
like($mother->{'name'}, qr/M&uuml;ller/, 'and in the maiden name');

# The tooltips' biographies too, which mention the mother, and keep their links
like($tree->{'bio'}, qr/Zo&euml; M&uuml;ller/, "the home person's biography uses entities") or diag($tree->{'bio'});
my ($father) = grep { $_->{'id'} eq 'I2' } @{$tree->{'parents'} // []};
like($father->{'bio'}, qr/Zo&euml; M&uuml;ller/, "and so does the father's") or diag($father->{'bio'});
like($father->{'bio'}, qr{<a href="/cgi-bin/page\.fcgi\?page=people&entry=I1">}, 'and its links still work');

# Whether each person is shown as living comes from is_alive(), not from
#	whether there's a date of death.  Louis and Marie have (impossible)
#	dates of birth within the last 120 years, so that only the burial or
#	cremation can show that they're dead
my %people;
my @todo = ($tree);
while(my $p = shift @todo) {
	$people{$p->{'id'}} = $p;
	push @todo, @{$p->{'parents'} // []};
}
for my $case (
	[ 'I1', 'a date of death' ],
	[ 'I4', 'a burial with no date of death' ],
	[ 'I5', 'a cremation with no date of death' ],
	[ 'I6', 'a DEAT record with no date' ],
	[ 'I7', 'born more than 120 years ago, no death record' ],
) {
	my ($xref, $why) = @{$case};
	ok(exists($people{$xref}), "$xref is in the tree") or next;
	ok(exists($people{$xref}{'alive'}), "$xref has an alive flag");
	ok(!$people{$xref}{'alive'}, "$xref is dead: $why");
	ok(!exists($people{$xref}{'death'}), "and has no date of death") unless($xref eq 'I1');
}

# The template must colour the boxes from the flag, not from the date of death
open(my $tmpl, '<', "$FindBin::Bin/../dynamic-site/templates/en/web/Web/VWF/Display/ancestors.tmpl") or BAIL_OUT("ancestors.tmpl: $!");
my $template = do { local $/; <$tmpl> };
close($tmpl);
like($template, qr/person\.alive\s*\?\s*"grayNode"\s*:\s*"blackNode"/, 'the ancestors page uses the alive flag');
unlike($template, qr/person\.death\s*\?\s*"blackNode"/, 'not the date of death');

done_testing();
