// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:varia/varia.dart';

@Feature('pix', description: 'Pix as a payment method')
abstract class PixPayment {
  Widget buildOption(BuildContext context);
}
