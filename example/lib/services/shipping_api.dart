/// Stand-in for a real backend client, registered in get_it.
class ShippingApi {
  double get baseRate => 15;
  double get freeShippingFrom => 100;
}
