use strict;
use warnings;
use Test::More;
use Test::Requires 'DBD::mysql';
use DBIx::Inspector;

# Set DBIX_INSPECTOR_TEST_MYSQL_DSN (and optionally _USER / _PASSWORD) to run
# against an existing, empty database. Otherwise Test::mysqld starts a
# temporary server when TEST_MYSQL is true.
my ($dsn, $user, $password, $mysqld);
if ($ENV{DBIX_INSPECTOR_TEST_MYSQL_DSN}) {
    $dsn      = $ENV{DBIX_INSPECTOR_TEST_MYSQL_DSN};
    $user     = $ENV{DBIX_INSPECTOR_TEST_MYSQL_USER};
    $password = $ENV{DBIX_INSPECTOR_TEST_MYSQL_PASSWORD};
} else {
    plan skip_all => "skip tests unless \$ENV{TEST_MYSQL} or \$ENV{DBIX_INSPECTOR_TEST_MYSQL_DSN} is set"
        unless $ENV{TEST_MYSQL};
    test_requires 'Test::mysqld';
    no warnings 'once';
    $mysqld = Test::mysqld->new(
        my_cnf => {
            'skip-networking' => '',    # no TCP socket
        }
    ) or plan skip_all => $Test::mysqld::errstr;
    $dsn = $mysqld->dsn(dbname => 'test');
}

sub connect_db {
    my %attr = @_;
    DBI->connect($dsn, $user, $password, {RaiseError => 1, %attr}) or die $DBI::errstr;
}

subtest 'basic' => sub {
    my $dbh = connect_db();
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
    my $inspector = DBIx::Inspector->new(dbh => $dbh);
    my @tables = $inspector->tables;
    is(join(",", sort map { $_->name } @tables), 'post,user');
    my ($post) = grep { $_->name eq 'post' } @tables;
    isa_ok $post, 'DBIx::Inspector::Table';
    ok $post;
    is(join(',', sort map { $_->name } $post->columns), 'body,post_id,user_id');
    is(join(',', sort map { $_->name } $post->primary_key), 'post_id');
    $dbh->do(qq{DROP TABLE $_}) for map { $_->name } @tables;
};

subtest 'foreign key' => sub {
    my $dbh = connect_db(mysql_multi_statements => 1);
    $dbh->do(q{
        CREATE TABLE other (id INT NOT NULL, PRIMARY KEY (id)) ENGINE=InnoDB;
        CREATE TABLE parent(id INT NOT NULL, PRIMARY KEY (id)) ENGINE=InnoDB;
        CREATE TABLE child(id INT, parent_id INT, INDEX par_ind (parent_id),
            FOREIGN KEY (parent_id) REFERENCES parent(id)
            ON DELETE SET NULL
        ) ENGINE=InnoDB;
    }) or die;
    my $inspector = DBIx::Inspector->new(dbh => $dbh);
    my $parent = $inspector->table('parent');
    {
        my $iter = $inspector->table('parent')->pk_foreign_keys();
        my $fk = $iter->next;
        is $fk->pkcolumn_name, 'id';
        is $fk->pktable_name, 'parent';
        is $fk->fktable_name, 'child';
        is $fk->fkcolumn_name, 'parent_id';
        is $iter->next, undef;
    }
    {
        my $iter = $inspector->table('child')->pk_foreign_keys();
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
        my $iter = $inspector->table('other')->pk_foreign_keys();
        is scalar($iter->all), 0;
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

subtest 'unique keys' => sub {
    my $dbh = connect_db();
    $dbh->do(q{
        CREATE TABLE member (
            id    INT NOT NULL PRIMARY KEY,
            email VARCHAR(255),
            org   VARCHAR(255),
            code  VARCHAR(255),
            note  VARCHAR(255),
            UNIQUE KEY member_email (email),
            UNIQUE KEY member_org_code (code, org),
            KEY member_note (note)
        ) ENGINE=InnoDB
    });
    my $inspector = DBIx::Inspector->new(dbh => $dbh);
    my @uks = $inspector->table('member')->unique_keys;
    is_deeply [ map { [ $_->name, [ $_->column_names ] ] } @uks ], [
        [ 'member_email',    ['email'] ],
        [ 'member_org_code', ['code', 'org'] ],
    ], 'unique keys in key order; no primary key or plain index';
    is_deeply [ map { $_->name } $uks[1]->columns ], ['code', 'org'], 'columns';
    $dbh->do(q{DROP TABLE member});
};

done_testing;

