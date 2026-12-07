import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../domain/capture.dart';

/// Where the app is right now: the full route path, the router URL when there
/// is one, and the route that new calls and errors belong to.
class RouteSnapshot {
  const RouteSnapshot(this.info, this.current, {this.below = const []});

  final RouteInfo info;

  /// The route on top, as an identity token. Null before the first route.
  final Route<Object?>? current;

  /// The routes still showing under [current] when it is a dialog, bottom
  /// sheet or menu: the popups under it and the page under them, bottom
  /// first. Empty when [current] is a page.
  final List<Route<Object?>> below;

  /// Every route on screen, bottom first: what a capture collects from.
  List<Route<Object?>> get shown => [...below, ?current];

  static const empty = RouteSnapshot(RouteInfo.unknown, null);
}

/// Works out the current route by reading the element tree, so the app needs
/// no navigator observer and no router package is required.
///
/// The navigator keeps the routes below the top one built (offstage), so the
/// whole stack is visible in the tree, bottom first. Nested navigators (tabs,
/// shell routes) are followed when they are on screen.
class RouteResolver {
  RouteResolver(this._root);

  /// Returns the element under which the app's navigators live.
  final Element? Function() _root;

  RouteSnapshot _cached = RouteSnapshot.empty;
  bool _stale = true;

  /// The current route. The tree only changes in a frame, so the answer is
  /// reused until the next frame ends, except during build, where a new
  /// screen's `initState` may be starting its first calls.
  RouteSnapshot resolve() {
    final scheduler = SchedulerBinding.instance;
    if (!_stale && scheduler.schedulerPhase != SchedulerPhase.persistentCallbacks) return _cached;
    _cached = resolveNow();
    if (_stale) {
      _stale = false;
      scheduler.addPostFrameCallback((_) => _stale = true);
    }
    return _cached;
  }

  /// Walks the tree now. Keeps the last good answer if the tree cannot be
  /// read, for example while it is being rebuilt.
  RouteSnapshot resolveNow() {
    final root = _root();
    if (root == null) return _cached;
    try {
      final walk = _Walk()..visit(root, nav: null, owner: null, hidden: false);
      final top = walk.navigators.firstOrNull;
      if (top == null) return RouteSnapshot(RouteInfo(path: '/', location: walk.location), null);
      final stack = <ModalRoute<Object?>>[];
      final path = StringBuffer();
      _write(top, path, stack);
      // A dialog, sheet or menu leaves the page under it on screen.
      var page = stack.length - 1;
      while (page > 0 && stack[page] is PopupRoute) {
        page--;
      }
      return RouteSnapshot(
        RouteInfo(path: path.isEmpty ? '/' : path.toString(), location: walk.location),
        stack.lastOrNull,
        below: page < 0 ? const [] : stack.sublist(page, stack.length - 1),
      );
    } on Object {
      return _cached;
    }
  }

  static void _write(_Nav nav, StringBuffer path, List<ModalRoute<Object?>> stack) {
    for (final node in nav.routes) {
      final route = node.route;
      if (!route.isActive) continue;
      stack.add(route);
      final segment = segmentFor(route, node.element);
      if (segment.isEmpty) {
        // The root route "/" is where every path starts: no segment.
      } else if (route is PopupRoute) {
        path.write(' › $segment');
      } else {
        path.write('/$segment');
      }
      final nested = node.navigators.where((n) => !n.hidden).firstOrNull;
      if (nested != null) _write(nested, path, stack);
    }
  }

  /// The path segment for one route: its name without slashes, or, for a
  /// route with no name, the type of the screen widget it shows.
  @visibleForTesting
  static String segmentFor(ModalRoute<Object?> route, Element scope) {
    final name = route.settings.name?.replaceAll(RegExp(r'^/+|/+$'), '');
    if (name != null) return name;
    if (route is PopupRoute) {
      return route.runtimeType.toString().contains('BottomSheet') ? 'BottomSheet' : 'Dialog';
    }
    return _screenWidget(scope) ?? route.runtimeType.toString().split('<').first;
  }

  /// The first widget under the route that is not part of the route's own
  /// framing (transitions, focus, semantics and so on).
  static String? _screenWidget(Element scope) {
    String? found;
    var visited = 0;
    void visit(Element element) {
      if (found != null || ++visited > 400) return;
      final widget = element.widget;
      final type = widget.runtimeType.toString().split('<').first;
      if ((widget is StatelessWidget || widget is StatefulWidget) &&
          !type.startsWith('_') &&
          !_framing.contains(type)) {
        found = type;
        return;
      }
      element.visitChildren(visit);
    }

    scope.visitChildren(visit);
    return found;
  }

  /// Public Flutter widgets that routes wrap around every screen.
  static const _framing = {
    'Builder',
    'StatefulBuilder',
    'AnimatedBuilder',
    'ListenableBuilder',
    'ValueListenableBuilder',
    'PageStorage',
    'FocusScope',
    'Focus',
    'FocusTraversalGroup',
    'Actions',
    'Shortcuts',
    'PrimaryScrollController',
    'Material',
    'AnimatedDefaultTextStyle',
    'AnimatedPhysicalModel',
    'AnimatedTheme',
    'Theme',
    'SlideTransition',
    'FadeTransition',
    'ScaleTransition',
    'RotationTransition',
    'SizeTransition',
    'DecoratedBoxTransition',
    'DualTransitionBuilder',
    'CupertinoPageTransition',
    'CupertinoFullscreenDialogTransition',
    'FadeUpwardsPageTransitionsBuilder',
    'ZoomPageTransitionsBuilder',
    'PredictiveBackPageTransitionsBuilder',
    'MediaQuery',
    'Directionality',
    'SafeArea',
    'Hero',
    'HeroControllerScope',
    'NotificationListener',
    'ScrollConfiguration',
    'DefaultTextStyle',
    'IconTheme',
    'TickerMode',
    'Visibility',
    'Semantics',
    'BlockSemantics',
    'ExcludeSemantics',
    'MergeSemantics',
    'GestureDetector',
    'RawGestureDetector',
    'Listener',
    'MouseRegion',
    'KeyedSubtree',
    'PopScope',
    'BackButtonListener',
  };
}

class _Nav {
  _Nav({required this.hidden});

  final bool hidden;
  final routes = <_RouteNode>[];
}

class _RouteNode {
  _RouteNode(this.route, this.element);

  final ModalRoute<Object?> route;
  final Element element;
  final navigators = <_Nav>[];
}

class _Walk {
  final navigators = <_Nav>[];
  String? location;

  void visit(Element element, {required _Nav? nav, required _RouteNode? owner, required bool hidden}) {
    final widget = element.widget;
    var currentNav = nav;
    var currentOwner = owner;
    var isHidden = hidden;

    if (location == null && widget is Router<Object?>) {
      final uri = widget.routeInformationProvider?.value.uri;
      if (uri != null) location = uri.toString();
    }

    if (widget is Navigator) {
      final created = _Nav(hidden: isHidden);
      (owner?.navigators ?? navigators).add(created);
      currentNav = created;
    } else if (currentNav != null && widget is InheritedModel<Object?>) {
      final route = _routeOf(widget);
      if (route != null) {
        final node = _RouteNode(route, element);
        currentNav.routes.add(node);
        currentOwner = node;
        // What hides the route itself (the overlay keeps lower routes
        // offstage) does not hide what is shown inside it.
        isHidden = false;
      }
    } else if ((widget is Offstage && widget.offstage) ||
        (widget is TickerMode && !widget.enabled) ||
        (widget is Visibility && !widget.visible) ||
        (widget is ExcludeFocus && widget.excluding)) {
      isHidden = true;
    } else if (widget is IndexedStack) {
      // Tabs: only the child at `index` is on screen. Its children sit one
      // level down, in order, under the stack's own render widget.
      element.visitChildren((stack) {
        var i = 0;
        stack.visitChildren(
          (child) => visit(child, nav: currentNav, owner: currentOwner, hidden: isHidden || i++ != widget.index),
        );
      });
      return;
    }

    element.visitChildren((child) => visit(child, nav: currentNav, owner: currentOwner, hidden: isHidden));
  }

  /// Flutter keeps the widget that scopes a route's subtree private, but it
  /// is a public [InheritedModel] with a public `route` field.
  static ModalRoute<Object?>? _routeOf(InheritedModel<Object?> widget) {
    try {
      final Object? route = (widget as dynamic).route;
      return route is ModalRoute<Object?> ? route : null;
    } on NoSuchMethodError {
      return null;
    }
  }
}
