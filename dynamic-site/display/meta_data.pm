# The meta_data page is Web::VWF's own, Web::VWF::Display::meta_data.  Because
# <display><directory> is set, Web::VWF only looks for pages in that directory
# and not in @INC, so this file is here to make meta_data a page and load the
# installed module.  Keep no code of the site's own in it.

require Web::VWF::Display::meta_data;

1;
