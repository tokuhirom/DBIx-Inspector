use strict;
use warnings;
use Test::More;
use Test::Requires {
    'DBD::SQLite' => 1.31
};
use DBIx::Inspector;

my $dbh = DBI->connect('dbi:SQLite:', '', '', {RaiseError => 1}) or die;
$dbh->{FetchHashKeyName} = 'NAME_lc'; # test for non default FetchHashKeyName
$dbh->do(q{
    create table mk (
        k1 int,
        k2 int,
        PRIMARY KEY(k1, k2)
    );
});
$dbh->do(q{
    create table post (
        post_id int unsigned not null primary key,
        user_id int,
        body varchar(255)
    );
});
$dbh->do(q{
    create table user (
        user_id int unsigned not null,
        name varchar(255)
    );
});
$dbh->do(q{
CREATE TABLE artist(
    artistid    INTEGER PRIMARY KEY, 
    artistname  TEXT
);
});
$dbh->do(q{
CREATE TABLE track(
    trackid     INTEGER,
    trackname   TEXT, 
    trackartist INTEGER,    -- Must map to an artist.artistid!
    FOREIGN KEY(trackartist) REFERENCES artist(artistid)
);
});
$dbh->do(q{
    CREATE TEMPORARY TABLE t1 (a,b);
});
$dbh->do(q{
    CREATE VIEW t2 AS SELECT * FROM user;
});
my $inspector = DBIx::Inspector->new(dbh => $dbh);
my @tables = $inspector->tables();
is(join(",", sort map { $_->name } @tables), 'artist,mk,post,track,user');
my ($post) = $inspector->tables('post');
ok $post;
is(join(',', sort map { $_->name } $post->columns), 'body,post_id,user_id');
is(join(',', sort map { $_->name } $post->primary_key), 'post_id');
is(join(',', sort map { $_->name } $inspector->views()), 't2', 'views');
subtest 'columns' => sub {
    subtest 'body' => sub {
        my $col = $post->column('body');
        is $col->data_type, undef;
        is lc $col->type_name, 'varchar';
        is $col->column_size, 255;
        is $col->column_def, undef;
    };
    subtest 'user_id' => sub {
        my $col = $post->column('user_id');
        is $col->data_type, undef;
        is lc $col->type_name, 'int', 'SQLite 3.37+ reports some type names in upper case';
        is $col->column_size, undef;
        is $col->column_def, undef;
    };
};

subtest 'multiple pk' => sub {
    my $mk = $inspector->table('mk');
    ok $mk;
    is(join(',', sort map { $_->name } $mk->primary_key), 'k1,k2');
};

subtest 'foreign key' => sub {
    my $dbh = DBI->connect('dbi:SQLite:', '', '', {RaiseError => 1, 'mysql_multi_statements' => 1}) or die;
    $dbh->do($_) for split /;/, q{
        CREATE TABLE other (id INT NOT NULL, PRIMARY KEY (id));
        CREATE TABLE parent(id INT NOT NULL, PRIMARY KEY (id));
        CREATE TABLE child(id INT, parent_id INT,
            FOREIGN KEY (parent_id) REFERENCES parent(id)
        );
        PRAGMA foreign_keys = ON;
    };
    my $inspector = DBIx::Inspector->new(dbh => $dbh);
    my $parent = $inspector->table('parent');
    {
        my $iter = $inspector->table('parent')->pk_foreign_keys();
        my $fk = $iter->next;
        if (ok $fk, 'pk_foreign_keys') {
            is $fk->pkcolumn_name, 'id';
            is $fk->pktable_name, 'parent';
            is $fk->fktable_name, 'child';
            is $fk->fkcolumn_name, 'parent_id';
            is $iter->next, undef;
        }
    }
    {
        my $iter = $inspector->table('child')->pk_foreign_keys();
        is scalar($iter->all), 0;
    }
    {
        my $iter = $inspector->table('other')->pk_foreign_keys();
        is scalar($iter->all), 0;
    }
    {
        my $iter = $inspector->table('parent')->fk_foreign_keys();
        is scalar($iter->all), 0;
    }
    {
        my $iter = $inspector->table('other')->fk_foreign_keys();
        is scalar($iter->all), 0;
    }
    {
        my $iter = $inspector->table('child')->fk_foreign_keys();
        my $fk = $iter->next;
        if (ok $fk, 'fk_foreign_keys') {
            is $fk->pkcolumn_name, 'id';
            is $fk->pktable_name, 'parent';
            is $fk->fktable_name, 'child';
            is $fk->fkcolumn_name, 'parent_id';
            is $iter->next, undef;
        }
    }
};

subtest 'unique keys' => sub {
    my $dbh = DBI->connect('dbi:SQLite:', '', '', {RaiseError => 1, PrintError => 0}) or die;
    $dbh->do(q{
        CREATE TABLE member (
            id    INTEGER PRIMARY KEY,
            email TEXT UNIQUE,
            org   TEXT,
            code  TEXT,
            note  TEXT,
            CONSTRAINT member_org_code UNIQUE (code, org)
        )
    });
    $dbh->do(q{CREATE INDEX member_note ON member (note)});
    $dbh->do(q{CREATE UNIQUE INDEX member_lower_note ON member (lower(note))});
    $dbh->do(q{CREATE UNIQUE INDEX member_partial ON member (note) WHERE note IS NOT NULL});
    $dbh->do(q{CREATE TABLE tag (name TEXT PRIMARY KEY, label TEXT)});
    $dbh->do(q{CREATE TABLE plain (a TEXT)});
    my $inspector = DBIx::Inspector->new(dbh => $dbh);

    my @uks = $inspector->table('member')->unique_keys;
    is_deeply [ map { [ $_->name, [ $_->column_names ] ] } @uks ], [
        [ 'sqlite_autoindex_member_1', ['email'] ],
        [ 'sqlite_autoindex_member_2', ['code', 'org'] ],
    ], 'unique keys in key order; no pk, plain, expression or partial index';
    is $uks[1]->table_name, 'member';
    is_deeply [ map { $_->name } $uks[1]->columns ], ['code', 'org'], 'columns';
    isa_ok(($uks[1]->columns)[0], 'DBIx::Inspector::Column');

    my $iter = $inspector->table('member')->unique_keys;
    is $iter->next->name, 'sqlite_autoindex_member_1', 'iterator';
    is $iter->next->name, 'sqlite_autoindex_member_2';
    is $iter->next, undef;

    is scalar(my @tag = $inspector->table('tag')->unique_keys), 0, 'text primary key is not a unique key';
    is scalar(my @plain = $inspector->table('plain')->unique_keys), 0, 'no unique keys';
};

done_testing;

