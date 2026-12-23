import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_info.dart';
import '../../../core/extensions/context_extensions.dart';
import '../../../core/theme/tokens/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/widgets.dart';
import '../../../shared/domain/tutorial/objetivo_tutorial.dart';
import '../../../shared/presentation/empleado_header.dart';
import '../../../shared/presentation/mascota/mascota_avatar.dart';
import '../../../shared/presentation/mascota/mascota_interactiva.dart';
import '../../../shared/presentation/mascota/vuelo_mascota.dart';
import '../../../shared/presentation/tutorial/ancla_tutorial.dart';
import '../../actualizacion/presentation/actualizacion_providers.dart';
import '../../actualizacion/presentation/actualizacion_view_model.dart';
import '../../actualizacion/presentation/actualizar_sheet.dart';
import '../../asistencias/public/domain.dart';
import '../../asistencias/public/providers.dart';
import '../../auth/public/domain.dart';
import '../../auth/public/providers.dart';
import '../../auth/public/ui.dart';
import '../../avisos/presentation/avisos_providers.dart';
import '../../avisos/presentation/bandeja_sheet.dart';
import '../../tutorial/public/providers.dart';
import '../../vacaciones/public/providers.dart';
import 'recordatorios_sync.dart';
import 'recordatorios_view_model.dart';
import 'salir_sheet.dart';

class PerfilPage extends ConsumerWidget {
  const PerfilPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usuario = ref.watch(usuarioActualProvider);
    final hoy = ref.watch(jornadaHoyProvider).value;

    return PageScaffold(
      headerContentHeight: 34,
      header: Row(
        children: [
          Expanded(child: Text('Perfil', style: context.text.headlineLarge)),
          const AppLogo(width: 48, height: 28),
        ],
      ),
      body: PageScrollView(
        topPadding: AppSpacing.sm,
        children: [
          _Encabezado(usuario: usuario, hoy: hoy),
          const _Preferencias(),
          const _Asistente(),
          _RecordatoriosSection(hoy: hoy),
          _Cuenta(usuario: usuario),
        ],
      ),
    );
  }
}

class _Encabezado extends ConsumerWidget {
  const _Encabezado({required this.usuario, required this.hoy});

  final Usuario usuario;
  final DiaAsistencia? hoy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final variant = colors.onSurfaceVariant;
    final disponibles = ref.watch(
      vacacionesViewModelProvider.select((v) => v.value?.saldo?.saldo),
    );
    // Las marcas de hoy según la misma interpretación que Inicio: no se
    // cuentan las que esperan revisión ni las rechazadas.
    final vivo = ref.watch(jornadaEnVivoProvider);
    // Sin información suficiente no se afirma que haya cero marcas.
    final marcas = vivo?.origen == OrigenJornada.insuficiente
        ? null
        : vivo?.marcasRegistradas;
    final enRevision = vivo?.marcasEnRevision ?? 0;
    final subtitulo = ref.watch(datosEmpleadoProvider).subtitulo;
    final entrada = hoy?.entradaEsperada;
    final salida = hoy?.salidaEsperada;

    Widget dato(String valor, String etiqueta, Color color) => Expanded(
      child: Column(
        children: [
          Text(valor, style: context.mono(color), textAlign: TextAlign.center),
          const SizedBox(height: AppSpacing.xs),
          Text(
            etiqueta,
            style: context.text.labelSmall?.copyWith(color: variant),
          ),
        ],
      ),
    );

    return Padding(
      // Espacio para lo que dice la mascota encima de su cara.
      padding: EdgeInsets.only(
        top: AppSpacing.xl + MediaQuery.textScalerOf(context).scale(20),
      ),
      child: Column(
        children: [
          // Tu mascota: la misma cara que te avisa en el resto de la app.
          // Viva: respira, saluda y reacciona al tocarla.
          // Mientras llega volando desde abajo, o guía el tutorial, aquí no se
          // muestra.
          Opacity(
            opacity:
                ref.watch(vueloMascotaProvider) == VueloMascota.haciaPerfil ||
                    ref.watch(tutorialViewModelProvider.select((s) => s.activo))
                ? 0
                : 1,
            child: KeyedSubtree(
              key: anclaMascotaPerfil,
              child: MascotaInteractiva(
                semilla: semillaMascota(usuario.id),
                nombre: usuario.nombre.trim().split(' ').first,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            usuario.nombreCompleto,
            textAlign: TextAlign.center,
            style: context.text.headlineMedium,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            subtitulo,
            textAlign: TextAlign.center,
            style: context.text.bodyMedium?.copyWith(color: variant),
          ),
          const SizedBox(height: AppSpacing.xs),
          CaptionText(usuario.email ?? '@${usuario.username}'),
          const SizedBox(height: AppSpacing.md + AppSpacing.sm),
          Row(
            children: [
              dato(
                (entrada == null || salida == null)
                    ? '—'
                    : Fmt.timeRange(entrada, salida, sep: '–'),
                'Jornada',
                colors.onSurface,
              ),
              const SizedBox(width: AppSpacing.sm),
              dato(
                disponibles == null ? '—' : Fmt.dias(disponibles),
                'Vacaciones',
                colors.primary,
              ),
              const SizedBox(width: AppSpacing.sm),
              dato(
                marcas == null
                    ? '—'
                    : '$marcas ${marcas == 1 ? 'marca' : 'marcas'}',
                enRevision > 0 ? 'Hoy · $enRevision en revisión' : 'Hoy',
                colors.onSurface,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Preferencias extends StatelessWidget {
  const _Preferencias();

  @override
  Widget build(BuildContext context) {
    return const AnclaTutorial(
      objetivo: ObjetivoTutorial.preferencias,
      child: GroupedList(
        header: 'Preferencias',
        children: [
          FilaAccesoBiometrico(),
          GroupedTile(
            icon: Icons.dark_mode_outlined,
            title: 'Modo oscuro',
            trailing: ThemeToggle(withIcons: false),
          ),
        ],
      ),
    );
  }
}

/// Bandeja de avisos, preferencia de la mascota flotante y tutorial.
class _Asistente extends ConsumerWidget {
  const _Asistente();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final noLeidos = ref.watch(avisosNoLeidosProvider);
    final mostrar = ref.watch(mostrarMascotaProvider);
    final colors = context.colors;
    return GroupedList(
      header: 'Asistente',
      children: [
        GroupedTile(
          icon: Icons.notifications_none_rounded,
          title: 'Avisos',
          subtitle: noLeidos == 0
              ? 'Todo al día'
              : noLeidos == 1
              ? '1 sin leer'
              : '$noLeidos sin leer',
          trailing: Icon(
            Icons.chevron_right_rounded,
            color: colors.onSurfaceVariant,
          ),
          onTap: () => showBandejaAvisos(context),
        ),
        GroupedTile(
          icon: Icons.emoji_emotions_outlined,
          title: 'Mostrar mascota',
          subtitle: mostrar ? null : 'Tus avisos quedan en «Avisos»',
          trailing: AppToggle(
            value: mostrar,
            onChanged: (v) =>
                ref.read(mostrarMascotaProvider.notifier).cambiar(v),
          ),
        ),
        GroupedTile(
          icon: Icons.explore_outlined,
          title: 'Ver tutorial',
          trailing: Icon(
            Icons.chevron_right_rounded,
            color: colors.onSurfaceVariant,
          ),
          onTap: ref.read(tutorialViewModelProvider.notifier).repetir,
        ),
      ],
    );
  }
}

class _RecordatoriosSection extends ConsumerWidget {
  const _RecordatoriosSection({required this.hoy});

  /// Jornada de hoy: de ahí salen la hora de entrada y el almuerzo.
  final DiaAsistencia? hoy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recordatorios = ref.watch(recordatoriosViewModelProvider).value;
    if (recordatorios == null) return const SizedBox.shrink();
    final vm = ref.read(recordatoriosViewModelProvider.notifier);

    final tramos =
        ref.watch(tramosReferenciaProvider).value ?? const <TramoJornada>[];
    final aviso = horaAvisoEntrada(tramos, hoy?.entradaEsperada);
    final pausa = pausaEntreTramos(tramos);
    final almuerzo = pausa == null ? null : Fmt.timeRange(pausa.$1, pausa.$2);
    final puedenRetrasarse = ref.watch(avisosPuedenRetrasarseProvider);

    Widget toggle(bool valor, Future<bool> Function(bool) cambiar) => AppToggle(
      value: valor,
      onChanged: (v) async {
        final pedirPermiso = await cambiar(v);
        if (!pedirPermiso || !context.mounted) return;
        if (await _explicarAvisosExactos(context)) {
          await vm.pedirAvisosExactos();
        }
      },
    );

    return GroupedList(
      header: 'Recordatorios',
      children: [
        GroupedTile(
          icon: Icons.alarm_rounded,
          title: 'Entrada mañana',
          subtitle: aviso == null ? null : 'Avisar a las ${Fmt.time12(aviso)}',
          trailing: toggle(
            recordatorios.entradaManana,
            vm.cambiarEntradaManana,
          ),
        ),
        GroupedTile(
          icon: Icons.restaurant_rounded,
          title: 'Almuerzo',
          subtitle: almuerzo,
          trailing: toggle(recordatorios.almuerzo, vm.cambiarAlmuerzo),
        ),
        GroupedTile(
          icon: Icons.beach_access_outlined,
          title: 'Estado de vacaciones',
          trailing: toggle(
            recordatorios.estadoVacaciones,
            vm.cambiarEstadoVacaciones,
          ),
        ),
        if (puedenRetrasarse)
          GroupedTile(
            icon: Icons.schedule_rounded,
            iconColor: context.kais.warning,
            title: 'Los avisos pueden llegar tarde',
            subtitle: 'Permite «Alarmas y recordatorios»',
            trailing: Icon(
              Icons.chevron_right_rounded,
              color: context.colors.onSurfaceVariant,
            ),
            onTap: vm.pedirAvisosExactos,
          ),
      ],
    );
  }
}

/// Explica por qué hace falta el permiso; `true` si el usuario acepta abrir
/// el ajuste del sistema.
Future<bool> _explicarAvisosExactos(BuildContext context) => showConfirmDialog(
  context,
  title: 'Avisos a la hora exacta',
  message:
      'Activa «Alarmas y recordatorios» para KAIS en el ajuste que se '
      'abrirá. Si no, pueden llegar hasta una hora tarde.',
  confirmLabel: 'Permitir',
  cancelLabel: 'Ahora no',
);

class _Cuenta extends ConsumerWidget {
  const _Cuenta({required this.usuario});

  final Usuario usuario;

  Future<void> _cerrarSesion(BuildContext context, WidgetRef ref) async {
    // Con huella o rostro, bloquear suele bastar y conserva la sesión.
    final opcion = ref.read(accesoBiometricoProvider).activo
        ? await showSalirSheet(context)
        : await showConfirmDialog(
            context,
            title: '¿Cerrar sesión?',
            message: 'Tendrás que ingresar de nuevo.',
            confirmLabel: 'Cerrar sesión',
            destructive: true,
          )
        ? OpcionSalir.cerrarSesion
        : null;
    switch (opcion) {
      case OpcionSalir.bloquear:
        ref.read(accesoBiometricoProvider.notifier).bloquear();
      case OpcionSalir.cerrarSesion:
        await ref.read(authViewModelProvider.notifier).signOut();
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final variant = colors.onSurfaceVariant;
    final info = ref.watch(appInfoProvider);
    final nueva = ref.watch(
      actualizacionViewModelProvider.select((e) => e.disponible),
    );
    final puedeActualizar = ref
        .watch(plataformaActualizacionProvider)
        .disponible;
    final estadoColor = usuario.activo ? context.kais.onTime : colors.error;
    final estado =
        '${usuario.estado[0].toUpperCase()}${usuario.estado.substring(1)}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(title: 'Cuenta'),
        const SizedBox(height: AppSpacing.md),
        GroupedList(
          children: [
            GroupedTile(
              icon: Icons.verified_user_outlined,
              title: 'Rol ${usuario.rol}',
              subtitle: '@${usuario.username}',
              trailing: Text(
                estado,
                style: context.text.labelMedium?.copyWith(color: estadoColor),
              ),
            ),
            GroupedTile(
              icon: Icons.info_outline_rounded,
              iconColor: variant,
              title: 'Versión de la app',
              subtitle: nueva == null
                  ? (puedeActualizar ? 'Buscar actualizaciones' : null)
                  : 'Disponible la ${nueva.versionName}',
              trailing: Text(info.versionVisible, style: context.mono(variant)),
              onTap: puedeActualizar
                  ? () async {
                      await ref
                          .read(actualizacionViewModelProvider.notifier)
                          .revisar(forzar: true);
                      if (context.mounted) await showActualizarSheet(context);
                    }
                  : null,
            ),
            GroupedTile(
              icon: Icons.code_rounded,
              iconColor: variant,
              title: 'Publicado por',
              trailing: Text(AppInfo.publisher, style: context.mono(variant)),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        TapScale(
          onTap: () => _cerrarSesion(context, ref),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.logout_rounded, size: 20, color: colors.error),
                const SizedBox(width: AppSpacing.sm),
                Text(
                  'Cerrar sesión',
                  style: context.text.labelLarge?.copyWith(color: colors.error),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
