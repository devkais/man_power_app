import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../features/asistencias/presentation/asistencias_page.dart';
import '../../features/inicio/presentation/inicio_page.dart';
import '../../features/perfil/presentation/perfil_page.dart';
import '../../features/vacaciones/presentation/vacaciones_page.dart';
import 'app_routes.dart';

/// Pestaña de la barra de navegación inferior.
class AppDestination {
  AppDestination({
    required this.path,
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.simbolo,
    required this.simboloSeleccionado,
    required this.builder,
  });

  final String path;
  final String label;
  final IconData icon;
  final IconData selectedIcon;

  /// SF Symbol de la barra nativa de iOS (normal y seleccionado).
  final String simbolo;
  final String simboloSeleccionado;
  final WidgetBuilder builder;

  /// La página de la pestaña, para desplazarla desde el tutorial.
  final raiz = GlobalKey();
}

void _marcar(BuildContext context) => GoRouter.of(context).abrirMarcar();

/// Pestañas principales, en orden. El router y la barra inferior se generan
/// a partir de esta lista, así que agregar un módulo es agregar una entrada.
final List<AppDestination> appDestinations = [
  AppDestination(
    path: AppRoutes.inicio,
    label: 'Inicio',
    icon: Icons.home_outlined,
    selectedIcon: Icons.home_rounded,
    simbolo: 'house',
    simboloSeleccionado: 'house.fill',
    builder: (_) => InicioPage(
      verAsistencias: (context) => context.go(AppRoutes.asistencias),
      marcarAsistencia: _marcar,
    ),
  ),
  AppDestination(
    path: AppRoutes.vacaciones,
    label: 'Vacaciones',
    icon: Icons.beach_access_outlined,
    selectedIcon: Icons.beach_access_rounded,
    simbolo: 'beach.umbrella',
    simboloSeleccionado: 'beach.umbrella.fill',
    builder: (_) => const VacacionesPage(),
  ),
  AppDestination(
    path: AppRoutes.asistencias,
    label: 'Asistencias',
    icon: Icons.fact_check_outlined,
    selectedIcon: Icons.fact_check_rounded,
    simbolo: 'list.clipboard',
    simboloSeleccionado: 'list.clipboard.fill',
    builder: (_) => const AsistenciasPage(marcarAsistencia: _marcar),
  ),
  AppDestination(
    path: AppRoutes.perfil,
    label: 'Perfil',
    icon: Icons.person_outline_rounded,
    selectedIcon: Icons.person_rounded,
    simbolo: 'person',
    simboloSeleccionado: 'person.fill',
    builder: (_) => const PerfilPage(),
  ),
];
