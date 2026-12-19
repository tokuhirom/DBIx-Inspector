package DBIx::Inspector::Driver::SQLite;
use strict;
use warnings;
use utf8;
use base qw/DBIx::Inspector::Driver::Base/;

# DBD::SQLite's table_info() and column_info() put the schema, table and
# column arguments into the query as string literals without quoting them, so
# a name containing a single quote breaks the query. Fetch every row instead
# and apply the search patterns here.
sub _table_info {
    my ($self, $catalog, $schema, $table, $type) = @_;
    my $sth = $self->dbh->table_info( $catalog, undef, undef, $type ) or return;
    return _filter_sth( $sth,
        TABLE_SCHEM => $schema,
        TABLE_NAME  => $table,
    );
}

sub _column_info {
    my ($self, $catalog, $schema, $table, $column) = @_;
    my $sth = $self->dbh->column_info( $catalog, undef, undef, undef ) or return;
    return _filter_sth( $sth,
        TABLE_SCHEM => $schema,
        TABLE_NAME  => $table,
        COLUMN_NAME => $column,
    );
}

# Convert a DBI search pattern (LIKE: '%' and '_' are wildcards) into a regexp.
# SQLite's LIKE is case-insensitive.
sub _pattern_to_regexp {
    my $pattern = shift;
    my $re = join '', map {
          $_ eq '%' ? '.*'
        : $_ eq '_' ? '.'
        : quotemeta($_)
    } split /([%_])/, $pattern;
    return qr/\A$re\z/si;
}

sub _filter_sth {
    my ($sth, %patterns) = @_;

    my @names = @{ $sth->{NAME_uc} };
    my %filter = map { $_ => _pattern_to_regexp($patterns{$_}) }
                 grep { defined $patterns{$_} } keys %patterns;

    my @rows;
    ROW: while (my $row = $sth->fetchrow_arrayref) {
        my %r;
        @r{@names} = @$row;
        for my $key (keys %filter) {
            next ROW unless defined $r{$key} && $r{$key} =~ $filter{$key};
        }
        push @rows, [@$row];
    }

    my $sponge = DBI->connect('DBI:Sponge:', '', '', { RaiseError => 1 });
    return $sponge->prepare( 'filtered', {
        rows          => \@rows,
        NUM_OF_FIELDS => scalar @names,
        NAME          => $sth->{NAME},
    } );
}

sub foreign_keys {
    my ($self, @args) = @_;

    local *DBD::SQLite::db::foreign_key_info = \&_dbd_sqlite_foreign_key_info_monkey_patch;
    return $self->SUPER::foreign_keys(@args);
}

sub table_infoall_arrayref {
    my $dbh = shift;
    my $sth = $dbh->table_info(@_) or return [];
    $dbh->selectall_arrayref( $sth, { Columns => {} } ) or [];
}

sub _dbd_sqlite_foreign_key_info_monkey_patch {
    my($dbh, $pkcat, $pkschem, $pktable, $fkcat, $fkschem, $fktable) = @_;

    my $sth = $dbh->table_info(undef, undef, undef, 'TABLE') or return;
    $sth = _filter_sth($sth, TABLE_SCHEM => $fkschem, TABLE_NAME => $fktable);

    my @dbi_fk_info;
    while (my $table = $sth->fetchrow_hashref()) {
        next if $table->{TABLE_NAME} =~ /\Asqlite_/;
        next unless (!defined $fktable) || $fktable eq '%' || $fktable eq $table->{TABLE_NAME};

        local $dbh->{FetchHashKeyName} = 'NAME_lc';
        my $sth = $dbh->prepare(sprintf(q{PRAGMA foreign_key_list(%s)}, $dbh->quote($table->{TABLE_NAME}))) or die $dbh->errstr;
        $sth->execute();
        while (my $fk = $sth->fetchrow_hashref()) {
            next unless !defined($pktable) || $pktable eq '%' || $pktable eq $fk->{table};
            push @dbi_fk_info, +{
                PKTABLE_CAT => undef,
                PKTABLE_SCHEM => undef, # TODO
                PKTABLE_NAME  => $fk->{table},
                PKCOLUMN_NAME => $fk->{to},
                FSKTABLE_CAT  => $table->{TABLE_CAT},
                FKTABLE_SCHEM => $table->{TABLE_SCHEM},
                FKTABLE_NAME  => $table->{TABLE_NAME},
                FKCOLUMN_NAME => $fk->{from},
                KEY_SEQ       => $fk->{seq},
            };
        }
    }

    my @NAMES = qw(
        PKTABLE_CAT PKTABLE_SCHEM PKTABLE_NAME PKCOLUMN_NAME PK_NAME
        FKTABLE_CAT FKTABLE_SCHEM FKTABLE_NAME FKCOLUMN_NAME FK_NAME
        KEY_SEQ UPDATE_RULE DELETE_RULE DEFERRABILITY
    );
    my $sponge = DBI->connect('DBI:Sponge:', '','')
        or return $dbh->DBI::set_err($DBI::err, "DBI::Sponge: $DBI::errstr");
    my $sponge_sth = $sponge->prepare("foreign_key_info", {
        rows => [map { [@{$_}{@NAMES}] } @dbi_fk_info],
        NUM_OF_FIELDS => scalar @NAMES,
        NAME => \@NAMES,
    }) or return $dbh->DBI::set_err($sponge->err(), $sponge->errstr());
    $sponge_sth;
}

1;

