package Web::VWF::Display::surnames;

# Display the surnames page

use Carp qw(croak);
use Web::VWF::Display;
use Scalar::Util qw(blessed);
use HTML::Entities ();
use Unicode::Normalize ();

our @ISA = ('Web::VWF::Display');

sub html {
	my $self = shift;
	my %args = (ref($_[0]) eq 'HASH') ? %{$_[0]} : @_;

	my $allowed = {
		'page' => 'surnames',
		'filename' => qr/[A-Z\s]+/i,
		'surname' => qr/[A-Z\s]+/i,
		'lang' => qr/^[A-Z][A-Z]/i,
		'lint_content' => qr/^\d$/
	};
	my %params = %{$self->{_info}->params({ allow => $allowed })};

	my $logger = $self->{'_logger'};

	if($logger) {
		$logger->trace(__PACKAGE__, ': entering html()');
	}

	delete $params{'page'};
	delete $params{'lint_content'};
	delete $params{'lang'};

	# Handles into the databases
	my $surnames = $args{'surnames'} or die "Missing required 'surnames' database handle";
	my $people = $args{'people'} or die "Missing required 'people' database handle";

	# Validate database handles are objects
	unless (blessed($surnames) && blessed($people)) {
		croak('Database handles must be blessed objects');
	}

	unless(scalar(keys %params)) {
		# Display the list of surnames
		if($logger) {
			$logger->debug(__PACKAGE__, ': calling SUPER::html on the entire database');
		}
		# New hashes, since the rows are read-only, each with the letter it
		# is listed under
		my @s = map { +{ %{$_}, initial => _initial($_->{'surname'}) } }
			$surnames->execute('SELECT DISTINCT surname, filename');

		# surnames.csv is in the order of the HTML, where "&Scaron;vigelj" comes
		# before "Ancenis", so sort by the letters themselves.  UNKNOWN stays first
		@s = map { $_->[1] }
			sort { $a->[0] cmp $b->[0] }
			map { [ (($_->{'surname'} eq 'UNKNOWN') ? '' : _plain($_->{'surname'})), $_ ] } @s;

		return $self->SUPER::html({ surnames => \@s, updated => $surnames->updated() });
	}

	# Look in the surnames.csv for the name given as the CGI argument and
	# find their details
	# Use hashref rather than hash to remove the empty values and copy less
	if(my $pref = $surnames->selectall_hashref(\%params)) {
		my @people = map { $people->fetchrow_hashref({ entry => exists($_->{'person'}) ? $_->{'person'} : 'UNKNOWN' }) } @{$pref};

		# If there's only one match, go straight to that person
		# For this to work, it would have to be called in the http() routine, not the html() routine
		# if(scalar(@people) == 1) {
			# my $script_name = $self->{_info}->script_name();
			# my $entry = $people[0]->{'entry'};
			# return "Location: $script_name?page=people&entry=$entry\n\n";
		# }

		@people = sort { $a->{'title'} cmp $b->{'title'} } @people;

		if($logger) {
			$logger->debug(__PACKAGE__, ': calling SUPER::html on the selected parameters');
		}
		# TODO: handle situation where look up fails
		return $self->SUPER::html({ people => \@people, updated => $surnames->updated() });
	}
	if($logger) {
                $logger->notice(__PACKAGE__, ": couldn't find any matches for surname $params{surname}");
        }
        return $self->SUPER::html({ updated => $surnames->updated() });
}

# Purpose:      Turn a surname as ged2site stores it, which is HTML, into plain
#               lower-case letters without accents, for sorting and for finding
#               the letter it is listed under.
#
# Entry:        $surname - a surname from surnames.csv, e.g. "&Scaron;vigelj".
#
# Exit:         The plain string, e.g. "svigelj".
#
# Side Effects: None.
#
# Notes:        An accented letter is written as an entity such as &zcaron;,
#               which isn't in HTML 4, so HTML::Entities can't decode it.  Only
#               the base letter is needed here, so take that from the entity's
#               name, and decode whatever is left (e.g. &apos;).
sub _plain
{
	my $surname = shift;

	$surname =~ s/&([A-Za-z])(?:acute|grave|caron|uml|circ|tilde|cedil|ring|slash|macr|breve|ogon|dot|strok);/$1/g;
	$surname = Unicode::Normalize::NFD(HTML::Entities::decode_entities($surname));
	$surname =~ s/\p{Mn}//g;	# Any accents that were written as characters

	return lc($surname);
}

# Purpose:      The heading a surname is listed under on the index of surnames:
#               its first letter, without any accent, so that "&Scaron;vigelj"
#               is under S rather than under "&".
#
# Entry:        $surname - a surname from surnames.csv.
#
# Exit:         One upper-case character, safe to put in HTML, or '?' for UNKNOWN
#               and for a name that doesn't start with a letter.
#
# Side Effects: None.
sub _initial
{
	my $surname = shift;

	return '?' if($surname eq 'UNKNOWN');

	my $initial = uc(substr(_plain($surname), 0, 1));

	return ($initial =~ /\A[A-Z]\z/) ? $initial : '?';
}

1;
