package DBIx::Inspector::Iterator::Array;
use strict;
use warnings;
use utf8;

sub new {
    my ($class, @items) = @_;
    bless { items => [@items] }, $class;
}

sub next { shift @{ $_[0]->{items} } }

sub all {
    my $self = shift;
    my @items = @{ $self->{items} };
    $self->{items} = [];
    return @items;
}

1;
__END__

=head1 NAME

DBIx::Inspector::Iterator::Array - iterator over a list built in memory

=head1 DESCRIPTION

Same interface as L<DBIx::Inspector::Iterator>.

=cut
