package Web::VWF::Data::history;

use strict;
use warnings;
use Database::Abstraction;

=head1 NAME

Web::VWF::Data::history - The database associated with the history template file

=head1 VERSION

Version 0.01

=cut

our $VERSION = '0.01';

our @ISA = ('Database::Abstraction');

# page.fcgi used to construct this with no_fixate => 1; Web::VWF calls
# new() with no arguments, so the default has to live here
sub new {
	my $class = shift;
	my %args = (ref($_[0]) eq 'HASH') ? %{$_[0]} : @_;

	$args{'no_fixate'} //= 1;

	return $class->SUPER::new(\%args);
}

1;
