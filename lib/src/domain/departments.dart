/// [names] as departments to keep or to offer: without spaces around them,
/// without blank ones, and each once whatever its case, as first written.
List<String> departmentNames(Iterable<String> names) {
  final seen = <String>{};
  return List.unmodifiable([
    for (final name in names.map((n) => n.trim()))
      if (name.isNotEmpty && seen.add(name.toLowerCase())) name,
  ]);
}

/// Whether [a] and [b] are one department: "backend" is "Backend".
bool sameDepartment(String a, String b) => a.trim().toLowerCase() == b.trim().toLowerCase();

/// Whether [a] and [b] name the same departments, in any order.
bool sameDepartments(List<String> a, List<String> b) =>
    a.every((name) => b.any((other) => sameDepartment(name, other))) &&
    b.every((name) => a.any((other) => sameDepartment(name, other)));
