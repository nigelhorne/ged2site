#!/usr/bin/env perl

# Tests for the dynamic site's places page, Web::VWF::Display::places:
#
#   Names are stored HTML encoded, so "St John's Wood" is "St John&#39;s Wood".
#	CGI::Info blocks any parameter containing ' or # as SQL injection,
#	which e-mailed "SQL injection attempt blocked for 'town=St John&#39;s
#	Wood'" and the page couldn't be shown.  Links therefore carry a hash of
#	the state and town (state_id, town_id), and the page turns it back into
#	the name.  The WAF itself isn't loosened: quotes are still blocked.
#   Names with hyphens (Ile-de-France) must be accepted, for older links.
#   The template's links must have no quote in them.
#
# The parameters go through a real CGI::Info, so its WAF is part of the test.
# The databases are made in a tempdir, so no generated site is needed

use strict;
use warnings;
use File::Spec;
use File::Temp qw(tempdir);
use FindBin;
use Test::More;

my $root = "$FindBin::Bin/..";

BEGIN {
	plan(skip_all => 'The dynamic site needs modules that are not installed')
		unless(eval {
			my $site = "$FindBin::Bin/../dynamic-site";
			require CGI::Info;
			require "$site/display/places.pm";
			require "$site/data/places.pm";
			1
		});
}

my $dir = tempdir(CLEANUP => 1);
open(my $out, '>', File::Spec->catfile($dir, 'places.csv')) or BAIL_OUT("places.csv: $!");
print $out join("\n",
	'entry!country!state!town!xref!name!year!date',
	'1!England!London!St John&#39;s Wood!I1!Ann Smith 1850 - 1900!1850!1850',
	'2!England!London!Hampstead!I2!Bob Smith 1852 - 1910!1852!1852',
	'3!France!Provence-Alpes-Cote d&#39;Azur!Bouches-du-Rhone!I3!Giovanna Desabran 1322 - 1379!1322!1322',
	'4!France!Ile-de-France!Paris!I4!Jean Martin 1800 - 1870!1800!1800',
), "\n";
close $out;
# Use the SQL path, as the site does: the real places.csv is bigger than
#	Database::Abstraction's max_slurp_size (16K).  Up to at least 0.57, its
#	in-memory path uses only one of the criteria and returns only one row.
#	Not 0, which is read with || and so means the default
Database::Abstraction::init({ directory => $dir, max_slurp_size => 1 });
my $places = Web::VWF::Data::places->new();

my $id = \&Web::VWF::Display::places::_place_id;

# Run the page with the given query string, returning what it gives the
#	template, and the HTTP status CGI::Info set
sub request
{
	my $query = shift;

	local $ENV{'GATEWAY_INTERFACE'} = 'CGI/1.1';
	local $ENV{'REQUEST_METHOD'} = 'GET';
	local $ENV{'QUERY_STRING'} = $query;

	my @given;
	no warnings 'redefine';
	local *Web::VWF::Display::html = sub { shift; push @given, $_[0]; return 'html' };
	local *CGI::Info::_warn = sub { };	# the blocked request is meant to warn
	use warnings 'redefine';

	my $info = CGI::Info->new();
	my $display = bless({ _info => $info }, 'Web::VWF::Display::places');
	$display->html({ places => $places });

	return ($given[0] // {}, $info->status());
}

subtest '_place_id' => sub {
	like($id->('St John&#39;s Wood'), qr/^[0-9a-f]{16}$/, 'hex digits only');
	is($id->('St John&#39;s Wood'), $id->('St John&#39;s Wood'), 'the same name always gives the same id');
	isnt($id->('St John&#39;s Wood'), $id->('Hampstead'), 'different names give different ids');
	like($id->("Z\x{fc}rich"), qr/^[0-9a-f]{16}$/, 'wide characters do not die');
	is($id->(undef), undef, 'no name, no id');
};

subtest 'the quote is still blocked' => sub {
	my $query = 'page=places&country=England&state=London&town=St%20John%26%2339%3Bs%20Wood';

	# Web::VWF reads the parameters with no allow list, which is where the
	#	live site's 403 and e-mail come from.  That must still happen
	local $ENV{'GATEWAY_INTERFACE'} = 'CGI/1.1';
	local $ENV{'REQUEST_METHOD'} = 'GET';
	local $ENV{'QUERY_STRING'} = $query;
	no warnings 'redefine';
	local *CGI::Info::_warn = sub { };
	use warnings 'redefine';
	my $info = CGI::Info->new();
	$info->params();
	is($info->status(), 403, "a name containing &#39; is blocked by CGI::Info's WAF");

	my ($given, $status) = request($query);
	ok(!defined($given->{'town'}), 'and the page is not given the town');
	isnt($status, 200, 'the request is rejected');
};

subtest 'town_id' => sub {
	my ($given, $status) = request('page=places&country=England&state_id=' . $id->('London') . '&town_id=' . $id->('St John&#39;s Wood'));
	is($status, 200, 'not blocked');
	is($given->{'town'}, 'St John&#39;s Wood', 'the id is turned back into the town');
	is($given->{'state'}, 'London', 'and the state');
	is_deeply($given->{'people'}, { I1 => 'Ann Smith 1850 - 1900' }, 'the people in that town are listed');
	ok(!exists($given->{'town_id'}) && !exists($given->{'state_id'}), 'the ids are not used as database columns');
};

subtest 'state_id with a quote in the name' => sub {
	my ($given, $status) = request('page=places&country=France&state_id=' . $id->('Provence-Alpes-Cote d&#39;Azur'));
	is($status, 200, 'not blocked');
	is($given->{'state'}, 'Provence-Alpes-Cote d&#39;Azur', 'the id is turned back into the state');
	is_deeply($given->{'towns'}, [ 'Bouches-du-Rhone' ], 'its towns are listed');
};

subtest 'unknown ids' => sub {
	my ($given) = request('page=places&country=England&state_id=0123456789abcdef');
	is_deeply($given->{'states'}, [ 'London' ], "a state that isn't found lists the country's states");

	($given) = request('page=places&country=England&state_id=' . $id->('London') . '&town_id=0123456789abcdef');
	is_deeply($given->{'towns'}, [ 'Hampstead', 'St John&#39;s Wood' ], "a town that isn't found lists the state's towns");

	($given, my $status) = request('page=places&country=England&state_id=London');
	is($status, 422, 'an id that is not hex is rejected');
};

subtest 'names are still accepted' => sub {
	my ($given, $status) = request('page=places&country=France&state=Ile-de-France');
	is($status, 200, 'a hyphenated state is allowed');
	is_deeply($given->{'towns'}, [ 'Paris' ], 'and its towns are listed');

	($given, $status) = request('page=places&country=England&state=London&town=Hampstead');
	is_deeply($given->{'people'}, { I2 => 'Bob Smith 1852 - 1910' }, 'a town given by name');
};

subtest 'template' => sub {
	plan(skip_all => 'Template Toolkit is not installed') unless(eval { require Template; 1 });

	my $template = Template->new({ INCLUDE_PATH => "$root/dynamic-site/templates/en/web", ABSOLUTE => 1 });

	foreach my $vars(
		{ country => 'England', state => 'London', towns => [ 'Hampstead', 'St John&#39;s Wood' ] },
		{ country => 'France', states => [ 'Ile-de-France', 'Provence-Alpes-Cote d&#39;Azur' ] },
		{ country => 'England', state => 'London', town => 'St John&#39;s Wood', people => { I1 => 'Ann Smith' } },
	) {
		my $html;
		$template->process('Web/VWF/Display/places.tmpl', { %{$vars}, place_id => $id }, \$html)
			or plan(skip_all => 'the template needs a plugin that is not installed: ' . $template->error());

		my @links = $html =~ /href="(\?page=places&amp;[^"]+)"/g;
		ok(scalar(@links), 'there are links to other places');
		foreach my $link(@links) {
			unlike($link, qr/(?:'|%27|#|%23)/, "no quote in $link");
			unlike($link, qr/[&;](?:state|town)=/, "no state or town name in $link");
		}
	}

	my $html;
	$template->process('Web/VWF/Display/places.tmpl', { country => 'England', state => 'London', towns => [ 'St John&#39;s Wood' ], place_id => $id }, \$html);
	my $town_id = $id->('St John&#39;s Wood');
	like($html, qr/town_id=$town_id&amp;state_id=\Q${\ $id->('London')}\E&amp;country=England/, 'a town links to its id');
};

done_testing();
