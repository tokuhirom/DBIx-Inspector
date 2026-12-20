package DBIx::Inspector::UniqueKey;
use strict;
use warnings;
use utf8;
use Class::Accessor::Lite;
Class::Accessor::Lite->mk_accessors(qw/inspector table_name name/);

sub new {
    my $class = shift;
    my %args = @_ == 1 ? %{ $_[0] } : @_;
    bless {%args}, $class;
}

sub column_names { @{ $_[0]->{column_names} } }

sub columns {
    my $self = shift;
    my %columns = map { $_->name => $_ } $self->inspector->columns($self->table_name);
    return map { $columns{$_} } $self->column_names;
}

1;
__END__

=encoding utf8

=head1 NAME

DBIx::Inspector::UniqueKey - unique key

=head1 SYNOPSIS

    for my $uk ($table->unique_keys) {
        print $uk->name, ': ', join(', ', $uk->column_names), "\n";
    }

=head1 METHODS

=over 4

=item $uk->name()

Name of the unique index (or constraint).

=item $uk->table_name()

Name of the table.

=item my @names = $uk->column_names();

Names of the columns in the key, in key order.

=item my @columns = $uk->columns();

L<DBIx::Inspector::Column> objects for the columns in the key, in key order.

=back

=head1 SEE ALSO

L<DBIx::Inspector::Table>

=cut
