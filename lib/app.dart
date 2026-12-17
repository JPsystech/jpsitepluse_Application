import "dart:async";
import "package:dio/dio.dart";
import "package:flutter/material.dart";
import "core/config/api_config.dart";
import "package:flutter_bloc/flutter_bloc.dart";
import "package:sitepulse_engineer/features/notifications/presentation/bloc/notifications_bloc.dart";

import "core/router/app_routes.dart";
import "core/router/navigation_service.dart";
import "core/theme/app_theme.dart";

class SitePulseAppFoundation extends StatelessWidget {
  const SitePulseAppFoundation({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<NotificationsBloc>(
          create: (_) => NotificationsBloc(),
        ),
      ],
      child: MaterialApp(
        builder: (context, child) => MaintenanceGuard(child: child ?? const SizedBox.shrink()),
        navigatorKey: NavigationService.navigatorKey,
        title: "JP SitePulse",
        theme: AppTheme.light(),
        initialRoute: AppRoutes.splash,
        onGenerateRoute: AppRoutes.onGenerateRoute,
        debugShowCheckedModeBanner: false,
      ),
    );
  }
}


class MaintenanceGuard extends StatefulWidget {
  const MaintenanceGuard({super.key, required this.child});
  final Widget child;
  @override
  State<MaintenanceGuard> createState() => _MaintenanceGuardState();
}

class _MaintenanceGuardState extends State<MaintenanceGuard> with WidgetsBindingObserver {
  bool _enabled = false;
  Timer? _timer;
  final Dio _dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 8), receiveTimeout: const Duration(seconds: 8)));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _check());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    try {
      final base = await resolveApiBaseUrl();
      final response = await _dio.get('$base/api/v1/maintenance-status');
      if (mounted && response.data is Map) {
        final enabled = response.data['enabled'] == true;
        if (_enabled != enabled) setState(() => _enabled = enabled);
      }
    } catch (_) { /* Keep the last known state and retry. */ }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _dio.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(children: [
    widget.child,
    if (_enabled) const Positioned.fill(child: Material(
      color: Color(0xfff1f5f9),
      child: SafeArea(child: Center(child: Padding(
        padding: EdgeInsets.all(28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.build_circle_outlined, size: 64, color: Color(0xff0f766e)),
          SizedBox(height: 20),
          Text('Under maintenance', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
          SizedBox(height: 12),
          Text('The application is temporarily unavailable while maintenance is in progress. Please try again shortly.', textAlign: TextAlign.center),
        ]),
      ))),
    )),
  ]);
}
