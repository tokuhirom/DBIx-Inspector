package DBIx::Inspector::Driver::mysql;
use strict;
use warnings;
use utf8;
use base qw/DBIx::Inspector::Driver::Base/;

# Without a schema, statistics_info() returns the indexes of tables with the
# same name in every database. Use the current database instead.
sub _statistics_info {
    my ($self, $table) = @_;
    my $schema = $self->schema;
    ($schema) = $self->dbh->selectrow_array('SELECT DATABASE()') unless defined $schema;
    return $self->dbh->statistics_info( $self->catalog, $schema, $table, 1, 0 );
}

sub foreign_keys {
    my ($self, @args) = @_;

    my $sth = $self->dbh->foreign_key_info(@args);
    Carp::croak($self->dbh->errstr) unless $sth;
    # Note: DBD::mysql returns PRIMARY KEY constraints in the foreing_key_info.
    #       -- 2010-11-28 tokuhirom
    my $iter = DBIx::Inspector::Iterator->new(
        callback => sub {
            DBIx::Inspector::ForeignKey->new( inspector => $self, %{ $_[0] } );
        },
        # XXX DBD::mysql has a bug
        skip_cb => sub { $_[0]->{FK_NAME} eq 'PRIMARY' },
        sth => $sth,
    );
    return wantarray ? $iter->all : $iter;
}

1;

