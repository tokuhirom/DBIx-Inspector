use strict;
use warnings;
use Test::More;
use Test::Requires 'DBD::Pg';
use DBIx::Inspector;

# Set DBIX_INSPECTOR_TEST_PG_DSN (and optionally _USER / _PASSWORD) to run
# against an existing, empty database. Otherwise Test::PostgreSQL starts a
# temporary server.
my ($dsn, $user, $password, $pgsql);
if ($ENV{DBIX_INSPECTOR_TEST_PG_DSN}) {
    $dsn      = $ENV{DBIX_INSPECTOR_TEST_PG_DSN};
    $user     = $ENV{DBIX_INSPECTOR_TEST_PG_USER};
    $password = $ENV{DBIX_INSPECTOR_TEST_PG_PASSWORD};
} else {
    test_requires 'Test::PostgreSQL';
    no warnings 'once';
    push @Test::PostgreSQL::SEARCH_PATHS, '/Library/PostgreSQL/9.0/';
    $pgsql = Test::PostgreSQL->new()
        or plan skip_all => $Test::PostgreSQL::errstr;
    $dsn = $pgsql->dsn;
}

sub connect_db {
    DBI->connect($dsn, $user, $password, {Warn => 0, RaiseError => 1}) or die $DBI::errstr;
}

subtest 'basic' => sub {
    my $dbh = connect_db();
    $dbh->do(q{
        create table post (
            post_id int8 not null primary key,
            user_id int8,
            body varchar(255)
        );
    });
    $dbh->do(q{
        create table usr (
            user_id int8 not null primary key,
            name varchar(255)
        );
    });
    $dbh->do(q{
        create table nopk (
            nopk_id serial not null,
            name varchar(255)
        );
    });
    my $inspector = DBIx::Inspector->new(dbh => $dbh);
    my @tables = $inspector->tables;
    is(join(",", sort map { $_->name } @tables), 'nopk,post,usr');
    my ($post) = grep { $_->name eq 'post' } @tables;
    isa_ok $post, 'DBIx::Inspector::Table';
    ok $post;
    is $post->schema, 'public';
    is $post->type, 'TABLE';
    is(join(',', sort map { $_->name } $post->columns), 'body,post_id,user_id');
    is(join(',', sort map { $_->name } $post->primary_key), 'post_id');
    my ($nopk) = grep { $_->name eq 'nopk' } @tables;
    # Older DBD::Pg returned undef from primary_key_info() for a table
    # without a primary key (DBIx::Inspector then returns a Null iterator);
    # newer ones return an empty statement handle.
    is $nopk->primary_key->next, undef, 'no primary key';
    is scalar(my @pk = $nopk->primary_key), 0;
};

subtest 'foreign key' => sub {
    my $dbh = connect_db();
    $dbh->do(q{
        CREATE TABLE other (id INT NOT NULL, PRIMARY KEY (id));
    });
    $dbh->do(q{
        CREATE TABLE parent(id INT NOT NULL, PRIMARY KEY (id));
    });
    $dbh->do(q{
        CREATE TABLE child(id INT, parent_id INT,
            FOREIGN KEY (parent_id) REFERENCES parent(id)
            ON DELETE SET NULL
        );
    }) or die;
    my $inspector = DBIx::Inspector->new(dbh => $dbh);
    my $parent = $inspector->table('parent');
    {
        my $iter = $inspector->table('parent')->pk_foreign_keys();
        my $fk = $iter->next;
        is $fk->pkcolumn_name, 'id';
        is $fk->pktable_name, 'parent';
        is $fk->fktable_name, 'child', 'fktable_name';
        is $fk->fkcolumn_name, 'parent_id';
        is $iter->next, undef;
    }
    {
        my $iter = $inspector->table('child')->pk_foreign_keys();
        is $iter->next(), undef;
        my @fks = $inspector->table('child')->pk_foreign_keys();
        is scalar @fks, 0;
    }
    {
        my $iter = $inspector->table('parent')->fk_foreign_keys();
        is $iter->next(), undef;
        my @fks = $inspector->table('parent')->fk_foreign_keys();
        is scalar @fks, 0;
    }
    {
        my $iter = $inspector->table('other')->pk_foreign_keys();
        is $iter->next(), undef;
        my @fks = $inspector->table('other')->pk_foreign_keys();
        is scalar @fks, 0;
    }
    {
        my $iter = $inspector->table('other')->fk_foreign_keys();
        is $iter->next(), undef;
        my @fks = $inspector->table('other')->fk_foreign_keys();
        is scalar @fks, 0;
    }
    {
        my $iter = $inspector->table('child')->fk_foreign_keys();
        my $fk = $iter->next;
        is $fk->pkcolumn_name, 'id';
        is $fk->pktable_name, 'parent';
        is $fk->fktable_name, 'child';
        is $fk->fkcolumn_name, 'parent_id';
        is $iter->next, undef;
    }
};


subtest 'system reserved word' => sub {
    my $dbh = connect_db();
    $dbh->do(q{
        create table "user" (
            "user" serial primary key,
            name varchar(255)
        );
    });
    my $inspector = DBIx::Inspector->new(dbh => $dbh);
    my @tables = $inspector->tables;
    ok( grep { $_->name eq 'user' } @tables );
    my ($user) =  $inspector->table('user');
    ok $user;
    is $user->schema, 'public';
    is $user->type, 'TABLE';
    is(join(',', sort map { $_->name } $user->columns), 'name,user');
    is(join(',', sort map { $_->name } $user->primary_key), 'user');
};




subtest 'unique keys' => sub {
    my $dbh = connect_db();
    $dbh->do(q{
        CREATE TABLE member (
            id    INT NOT NULL PRIMARY KEY,
            email TEXT CONSTRAINT member_email UNIQUE,
            org   TEXT,
            code  TEXT,
            note  TEXT,
            CONSTRAINT member_org_code UNIQUE (code, org)
        )
    });
    $dbh->do(q{CREATE INDEX member_note ON member (note)});
    $dbh->do(q{CREATE UNIQUE INDEX member_lower_note ON member (lower(note))});
    $dbh->do(q{CREATE UNIQUE INDEX member_partial ON member (note) WHERE note IS NOT NULL});
    $dbh->do(q{CREATE UNIQUE INDEX member_include ON member (note) INCLUDE (org)});
    my $inspector = DBIx::Inspector->new(dbh => $dbh);
    my @uks = $inspector->table('member')->unique_keys;
    is_deeply [ map { [ $_->name, [ $_->column_names ] ] } @uks ], [
        [ 'member_email',    ['email'] ],
        [ 'member_include',  ['note'] ],
        [ 'member_org_code', ['code', 'org'] ],
    ], 'unique keys in key order; no pk, plain, expression or partial index, no INCLUDE columns';
    is_deeply [ map { $_->name } $uks[2]->columns ], ['code', 'org'], 'columns';
    $dbh->do(q{DROP TABLE member});
};

done_testing;

