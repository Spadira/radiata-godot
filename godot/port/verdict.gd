extends RefCounted
## The last line of a check: how many cases it has tried and how many of them were wrong.
## "0 WRONG" only stands there when something was tried. Else it is NO VERDICT, which nobody can take for a pass.


## The line itself. what: the name of the cases.
static func line(name: String, cases: int, wrong: int, what := "cases") -> String:
	if cases <= 0 and wrong <= 0:
		return "%s: NO VERDICT, nothing was tried" % name
	return "%s: %d %s, %d WRONG" % [name, cases, what, wrong]


## A part that was asked for by its name: 0 if the check has it, else it says so and gives 1 for the wrong ones.
static func missing(check: Object, part: String) -> int:
	if check.has_method("_" + part):
		return 0
	print("WRONG  there is no part \"%s\"" % part)
	return 1
