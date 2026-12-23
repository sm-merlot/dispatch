/// Holds one value that is either a [T] or a [V], usually a result or an
/// error. Replaces the class of the same name in moxlib (GPL-3).
class Result<T, V> {
  const Result(this._value) : assert(_value is T || _value is V, 'Neither of the two types');

  final Object? _value;

  bool isType<S>() => _value is S;

  S get<S>() => _value as S;
}

/// Whether [premise] being true makes [conclusion] true.
bool implies(bool premise, bool conclusion) => !premise || conclusion;
