#!/usr/bin/env perl

# is_alive() guesses whether someone with no date of birth is dead from their
#	residences and from the dates of birth of their parents and children.
#	It used to treat anything in 1900 or earlier as a sign of death, so:
#	- someone whose father was born in 1900 counted as dead, though they
#	  could have been born in the 1940s, and
#	- the cut-off didn't move with the years, unlike the ASSUME_NOT_LIVING
#	  test for people whose date of birth is known.
#	Now the cut-off is ASSUME_NOT_LIVING years ago, and the parents' and
#	children's dates allow for the ages at which people have children.
#	The years here are worked out from the current year, so the test still
#	means the same thing next year.

use strict;
use warnings;
use File::Temp qw(tempfile tempdir);
use FindBin;
use IPC::Run qw(run);
use Test::More;

# Must match ged2site
use constant ASSUME_NOT_LIVING => 120;
use constant MIN_PARENT_AGE => 12;
use constant MAX_FATHER_AGE => 80;
use constant MAX_MOTHER_AGE => 55;

# Run ged2site in a directory of our own, since it removes and recreates
#	static-site/ and dynamic-site/databases in the current directory
my $ged2site = "$FindBin::Bin/../ged2site";
my $workdir = tempdir(CLEANUP => 1);
mkdir("$workdir/dynamic-site") or BAIL_OUT("$workdir/dynamic-site: $!");
chdir($workdir) or BAIL_OUT("$workdir: $!");

# Leave the work directory so that it can be removed
END { chdir('/') }

# Anyone born before this year is assumed to be dead
my $cutoff = (localtime)[5] + 1900 - ASSUME_NOT_LIVING;

# xref => [ expected alive (1/0), why, GEDCOM lines for the person ]
#	Nobody but the home person (I1) has a date of birth or a death record
my %cases = (
	I2 => [ 0, 'residence before the cut-off', "1 RESI\n2 DATE " . ($cutoff - 1) . "\n2 PLAC Paris, France\n" ],
	I3 => [ 1, 'residence after the cut-off', "1 RESI\n2 DATE " . ($cutoff + 5) . "\n2 PLAC Paris, France\n" ],
	I4 => [ 0, 'child born less than MIN_PARENT_AGE years after the cut-off', "1 FAMS \@F4\@\n" ],
	I6 => [ 1, 'child born more than MIN_PARENT_AGE years after the cut-off', "1 FAMS \@F6\@\n" ],
	I8 => [ 0, 'father born more than MAX_FATHER_AGE years before the cut-off', "1 FAMC \@F8\@\n" ],
	I10 => [ 1, 'father born less than MAX_FATHER_AGE years before the cut-off (was assumed dead before)', "1 FAMC \@F10\@\n" ],
	I12 => [ 0, 'mother born more than MAX_MOTHER_AGE years before the cut-off', "1 FAMC \@F12\@\n" ],
	I14 => [ 1, 'mother born less than MAX_MOTHER_AGE years before the cut-off', "1 FAMC \@F14\@\n" ],
	I16 => [ 1, '"aft" residence date, which has no latest year', "1 RESI\n2 DATE AFT " . ($cutoff - 50) . "\n2 PLAC Paris, France\n" ],
);

my $ged = <<"END";
0 HEAD
1 SOUR ged2site
1 GEDC
2 VERS 5.5
1 CHAR UTF-8
0 \@I1\@ INDI
1 NAME Paul /Dupont/
1 SEX M
1 BIRT
2 DATE 1 JAN 1850
1 DEAT
2 DATE 1 JAN 1920
END

my %names = (
	I2 => 'Alain', I3 => 'Bernard', I4 => 'Claude', I6 => 'Denis', I8 => 'Emile',
	I10 => 'Fernand', I12 => 'Gaston', I14 => 'Henri', I16 => 'Jules',
);
for my $xref (sort keys %cases) {
	$ged .= "0 \@$xref\@ INDI\n1 NAME $names{$xref} /Martin/\n1 SEX M\n" . $cases{$xref}->[2];
}

# The relatives whose dates of birth are the clues, and their families
my @relatives = (
	# [ relative's xref, sex, year of birth, family, role in the family, subject ]
	[ 'I5', 'M', $cutoff + MIN_PARENT_AGE - 1, 'F4', 'CHIL', 'I4' ],
	[ 'I7', 'M', $cutoff + MIN_PARENT_AGE + 5, 'F6', 'CHIL', 'I6' ],
	[ 'I9', 'M', $cutoff - MAX_FATHER_AGE - 1, 'F8', 'HUSB', 'I8' ],
	[ 'I11', 'M', $cutoff - MAX_FATHER_AGE + 10, 'F10', 'HUSB', 'I10' ],
	[ 'I13', 'F', $cutoff - MAX_MOTHER_AGE - 1, 'F12', 'WIFE', 'I12' ],
	[ 'I15', 'F', $cutoff - MAX_MOTHER_AGE + 5, 'F14', 'WIFE', 'I14' ],
);
for my $r (@relatives) {
	my ($xref, $sex, $yob, $fam, $role, $subject) = @{$r};
	my $link = ($role eq 'CHIL') ? 'FAMC' : 'FAMS';
	$ged .= "0 \@$xref\@ INDI\n1 NAME Relative$xref /Martin/\n1 SEX $sex\n1 BIRT\n2 DATE 1 JAN $yob\n1 $link \@$fam\@\n";
	if($role eq 'CHIL') {
		# The subject is the child's father
		$ged .= "0 \@$fam\@ FAM\n1 HUSB \@$subject\@\n1 CHIL \@$xref\@\n";
	} else {
		$ged .= "0 \@$fam\@ FAM\n1 $role \@$xref\@\n1 CHIL \@$subject\@\n";
	}
}
$ged .= "0 TRLR\n";

my ($fh, $gedfile) = tempfile(SUFFIX => '.ged', UNLINK => 1);
print $fh $ged;
close($fh);

my ($out, $err);
run([ $^X, $ged2site, '-h', 'Paul Dupont', $gedfile ], \undef, \$out, \$err);
is($? >> 8, 0, "ged2site runs") or diag($err);

# The alive column of people.csv is is_alive()'s answer
open(my $in, '<', 'dynamic-site/databases/people.csv') or BAIL_OUT("people.csv: $!");
my $header = <$in>;
chomp($header);
my @columns = split(/!/, $header);
my ($alive_col) = grep { $columns[$_] eq 'alive' } 0..$#columns;
my %alive;
while(my $line = <$in>) {
	my @fields = split(/!/, $line);
	$alive{$fields[0]} = $fields[$alive_col];
}
close($in);

for my $xref (sort { substr($a, 1) <=> substr($b, 1) } keys %cases) {
	my ($expect, $why) = @{$cases{$xref}};
	ok(defined($alive{$xref}), "$xref is in people.csv") or next;
	is($alive{$xref} ? 1 : 0, $expect, ($expect ? 'alive' : 'dead') . ": $why");
}

done_testing();
