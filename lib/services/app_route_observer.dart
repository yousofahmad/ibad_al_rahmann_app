import 'package:flutter/material.dart';

import 'resume_state_service.dart';

/// Notifies route-aware screens when a pushed page is popped above them.
final RouteObserver<PageRoute<dynamic>> appRouteObserver =
    RouteObserver<PageRoute<dynamic>>();

/// Case 51: persists last tab + whitelisted screen for cold resume.
final ResumeRouteObserver resumeRouteObserver = ResumeRouteObserver();
