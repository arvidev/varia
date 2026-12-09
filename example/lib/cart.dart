import 'package:flutter/foundation.dart';

class Product {
  const Product(this.name, this.price);
  final String name;
  final double price;
}

const products = [
  Product('Coffee beans', 39.90),
  Product('Ceramic mug', 24.50),
  Product('Pour-over kit', 119.00),
];

class Cart extends ChangeNotifier {
  final List<Product> items = [];

  double get total => items.fold(0, (sum, p) => sum + p.price);

  void add(Product product) {
    items.add(product);
    notifyListeners();
  }

  void clear() {
    items.clear();
    notifyListeners();
  }
}

String money(double value) => 'R\$ ${value.toStringAsFixed(2)}';
