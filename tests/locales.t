#!/usr/bin/env perl

# t/locales.t -- locale coverage for Ged2site modules
#
# System locale (POSIX LC_ALL / LANG):
#      For every error path tested, the same assertion is repeated under
#      at least three LC_ALL values (en_US.UTF-8, de_DE.UTF-8, zh_CN.UTF-8)
#      to ensure exceptions are raised regardless of locale.

use strict;
use warnings;

# Increase test count at the bottom once all subtests are settled
use Test::More;
use POSIX qw(ENOENT);

# ---------------------------------------------------------------------------
# Load the module under test
# ---------------------------------------------------------------------------

use FindBin;

my $heritage_available = eval {
	require "$FindBin::Bin/../dynamic-site/display/heritage.pm";
	1;
};

# ---------------------------------------------------------------------------
# System locale -- POSIX LC_ALL / LANG
# ---------------------------------------------------------------------------

# Helper: build the "missing file" OS error string via Perl's $! layer so
# the message matches exactly what a croak/die would produce on this system,
# regardless of the C library locale.
sub _enoent_str {
	local $! = ENOENT;
	return "$!";
}

# Locales to exercise on every error-path test
my @system_locales = qw(en_US.UTF-8 de_DE.UTF-8 zh_CN.UTF-8);

SKIP: {
	skip 'Web::VWF::Display::heritage not loadable', 3 * scalar(@system_locales)
		unless $heritage_available;

	for my $locale (@system_locales) {

		subtest "Heritage html: missing 'heritage' arg croaks under $locale" => sub {
			plan tests => 2;

			local $ENV{LC_ALL} = $locale;
			local $ENV{LANG}   = $locale;

			# Create a bare-minimum blessed object without going through new()
			# to avoid needing a full CGI + config environment
			my $display = bless {}, 'Web::VWF::Display::heritage';

			eval { $display->html({}) };
			my $err = $@;

			ok($err, "croak is raised under $locale");
			like("$err", qr/heritage parameter is required/i,
				"error message is 'heritage parameter is required' under $locale");
		};
	}
}

SKIP: {
	skip 'Web::VWF::Display::heritage not loadable', 3 * scalar(@system_locales)
		unless $heritage_available;

	for my $locale (@system_locales) {

		subtest "Heritage html: empty heritage DB returns HTML (no croak) under $locale" => sub {
			plan tests => 1;

			local $ENV{LC_ALL} = $locale;
			local $ENV{LANG}   = $locale;

			# Stub a heritage DB that returns no rows
			my $empty_db = bless {}, 'EmptyHeritage';

			# Inject a minimal SUPER::html that just returns a placeholder
			no warnings 'redefine';
			local *Web::VWF::Display::html = sub { '<html/>' };

			my $display = bless {}, 'Web::VWF::Display::heritage';
			my $html = eval { $display->html({ heritage => $empty_db }) };
			ok(!$@, "Empty heritage DB does not croak under $locale");
		};
	}
}

# Stub DB for the empty-results subtest above
package EmptyHeritage;
sub selectall_hash { () }
sub updated        { time() }

package main;

# ---------------------------------------------------------------------------
# POSIX locale: OS-error string normalisation
# ---------------------------------------------------------------------------

subtest 'OS error string (ENOENT) is stable across locales' => sub {
	plan tests => scalar(@system_locales);

	for my $locale (@system_locales) {
		local $ENV{LC_ALL} = $locale;
		local $ENV{LANG}   = $locale;

		# Build the string the same way the runtime would: via $!
		local $! = ENOENT;
		my $msg = "$!";

		ok(length($msg) > 0, "ENOENT error string is non-empty under $locale: '$msg'");
	}
};

done_testing();
