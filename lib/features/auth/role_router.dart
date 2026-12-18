import 'package:flutter/material.dart';
import 'package:ud_putra_kasir/core/database/local_database.dart';
import 'package:ud_putra_kasir/features/auth/rooms/superuser_shell.dart';
import 'package:ud_putra_kasir/features/auth/login_main_page.dart';
import 'package:ud_putra_kasir/features/auth/salesman_policy.dart';
import 'package:ud_putra_kasir/features/auth/rooms/salesman_shell.dart';

Widget getHomeByRole(UserData user) {
  if (SalesmanPolicy.isOwnerRole(user.role)) return const SuperuserShell();
  if (SalesmanPolicy.isSalesmanRole(user.role)) {
    return SalesmanShell(user: user);
  }
  // Role lama Admin/Kasir tidak lagi mempunyai ruang.
  return const LoginMainPage();
}