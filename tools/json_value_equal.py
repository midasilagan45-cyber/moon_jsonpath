"""JSON value equality: booleans are not numbers; number spellings may differ."""
def json_value_equal(a, b):
    if type(a) is bool or type(b) is bool:
        return a is b
    if isinstance(a, dict) or isinstance(b, dict):
        return (isinstance(a, dict) and isinstance(b, dict) and a.keys() == b.keys()
                and all(json_value_equal(a[k], b[k]) for k in a))
    if isinstance(a, list) or isinstance(b, list):
        return (isinstance(a, list) and isinstance(b, list) and len(a) == len(b)
                and all(json_value_equal(x, y) for x, y in zip(a, b)))
    return a == b
