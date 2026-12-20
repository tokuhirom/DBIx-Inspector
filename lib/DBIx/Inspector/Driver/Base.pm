package DBIx::Inspector::Driver::Base;
use strict;
use warnings;
use utf8;
use DBIx::Inspector::ForeignKey;
use DBIx::Inspector::UniqueKey;
use DBIx::Inspector::Iterator::Array;
use Carp ();
use Class::Accessor::Lite;
Class::Accessor::Lite->mk_accessors(qw/dbh catalog schema driver/);

sub new {
    my $class = shift;
    my %args = @_==1 ? %{$_[0]} : @_;
    bless {%args}, $class;
}

sub tables {
    my ($self, $table) = @_;
    return $self->_tables($table, 'TABLE');
}

sub views {
    my ($self, $table) = @_;
    return $self->_tables($table, 'VIEW');
}

# EXPERIMENTAL
sub tables_and_views {
    my ($self, $table) = @_;
    return $self->_tables($table, "'VIEW','TABLE'");
}

# EXPERIMENTAL
sub table_or_view {
    my ($self, $table_or_view) = @_;
    Carp::croak("missing mandatory parameter: table_or_view") unless defined $table_or_view;
    return $self->tables_and_views($table_or_view)->next;
}

sub _tables {
    my ($self, $table, $type) = @_;

    my $sth = $self->{dbh}->table_info( $self->catalog, $self->schema, $table, $type );

    my $iter = DBIx::Inspector::Iterator->new(
        callback => sub { DBIx::Inspector::Table->new(inspector => $self, %{$_[0]}) },
        sth =>$sth,
    );
    return wantarray ? $iter->all : $iter;
}

sub table {
    my ($self, $table) = @_;
    Carp::croak("missing mandatory parameter: table") unless defined $table;
    return $self->tables($table)->next;
}

sub view {
    my ($self, $view) = @_;
    Carp::croak("missing mandatory parameter: view") unless defined $view;
    return $self->views($view)->next;
}

sub primary_key {
    my ($self, $table) = @_;

    my $sth = $self->dbh->primary_key_info( $self->catalog, $self->schema, $table );
    my $iter = DBIx::Inspector::Iterator->new(
        callback => sub { DBIx::Inspector::Column->new(inspector => $self, %{$_[0]}) },
        sth =>$sth,
    );
    return wantarray ? $iter->all : $iter;
}

sub columns {
    my ($self, $table, $column) = @_;
    $column = '%' if not defined $column;

    my $sth = $self->dbh->column_info( $self->catalog, $self->schema, $table, $column );
    my $iter = DBIx::Inspector::Iterator->new(
        callback =>
          sub { DBIx::Inspector::Column->new( table => $self, %{ $_[0] } ) },
        sth => $sth,
    );
    return wantarray ? $iter->all : $iter;
}

sub unique_keys {
    my ($self, $table) = @_;
    Carp::croak("missing mandatory parameter: table") unless defined $table;

    my @keys;
    if (my $sth = $self->_statistics_info($table)) {
        my (%rows_of, @names);
        while (my $row = $sth->fetchrow_hashref('NAME_uc')) {
            # skip the table-level row and non-unique indexes
            next unless defined $row->{INDEX_NAME} && defined $row->{NON_UNIQUE};
            next if $row->{NON_UNIQUE};
            my $name = $row->{INDEX_NAME};
            push @names, $name unless $rows_of{$name};
            push @{ $rows_of{$name} }, $row;
        }

        my $pk = join "\0", sort map { $_->name } $self->primary_key($table);
        my %partial = map { $_ => 1 } $self->_partial_indexes($table);

        INDEX: for my $name (sort @names) {
            next if $partial{$name};
            my @rows = sort { $a->{ORDINAL_POSITION} <=> $b->{ORDINAL_POSITION} }
                       grep { $self->_is_unique_key_column($_) } @{ $rows_of{$name} };
            for my $row (@rows) {
                # an expression index or a partial index does not make the
                # columns unique
                next INDEX if !defined $row->{COLUMN_NAME}
                           || defined $row->{FILTER_CONDITION};
            }
            next unless @rows;
            my @column_names = map { $_->{COLUMN_NAME} } @rows;
            # the primary key is available via primary_key()
            next if $pk ne '' && $pk eq join "\0", sort @column_names;
            push @keys, DBIx::Inspector::UniqueKey->new(
                inspector    => $self,
                table_name   => $table,
                name         => $name,
                column_names => \@column_names,
            );
        }
    }
    return wantarray ? @keys : DBIx::Inspector::Iterator::Array->new(@keys);
}

# Drivers can override these.
sub _statistics_info {
    my ($self, $table) = @_;
    return $self->dbh->statistics_info( $self->catalog, $self->schema, $table, 1, 0 );
}

sub _is_unique_key_column { 1 }

sub _partial_indexes { () }

sub foreign_keys {
    my ($self, @args) = @_;

    my $sth = $self->dbh->foreign_key_info(@args);
    Carp::croak($self->dbh->errstr) unless $sth;
    my $iter = DBIx::Inspector::Iterator->new(
        callback => sub {
            DBIx::Inspector::ForeignKey->new( inspector => $self, %{ $_[0] } );
        },
        sth => $sth,
    );
    return wantarray ? $iter->all : $iter;
}

1;

