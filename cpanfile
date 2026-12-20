requires 'perl', '5.024';
requires 'Class::Accessor::Lite', '0.05';
requires 'DBI';
requires 'Module::Load';

on configure => sub {
    requires 'Module::Build::Tiny', '0.035';
};

on test => sub {
    requires 'Test::More', '0.98';
    requires 'Test::Requires';
};
