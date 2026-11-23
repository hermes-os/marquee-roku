' A tiny test harness for the rule libraries, run by the brs interpreter
' (tests/test_rules.py). Each suite file defines `function suite_<name>() as object`
' returning [["test name", functionRef], ...]; main.brs lists the suites.

function tNew() as object
    return { failures: [], checks: 0, current: "" }
end function

sub tCheck(t as object, ok as boolean, message as string)
    t.checks = t.checks + 1
    if not ok then t.failures.Push(t.current + ": " + message)
end sub

sub tEq(t as object, actual as dynamic, expected as dynamic, message as string)
    ok = false
    if type(actual) = type(expected) or (tIsNum(actual) and tIsNum(expected)) or (tIsStr(actual) and tIsStr(expected)) then
        if actual = invalid and expected = invalid then
            ok = true
        else if actual <> invalid and expected <> invalid then
            ok = actual = expected
        end if
    end if
    tCheck(t, ok, message + " (got " + tShow(actual) + ", expected " + tShow(expected) + ")")
end sub

function tIsNum(v as dynamic) as boolean
    tp = type(v)
    return tp = "Integer" or tp = "roInt" or tp = "roInteger" or tp = "Float" or tp = "roFloat" or tp = "Double" or tp = "roDouble" or tp = "LongInteger" or tp = "roLongInteger"
end function

function tIsStr(v as dynamic) as boolean
    return type(v) = "String" or type(v) = "roString"
end function

function tShow(v as dynamic) as string
    if v = invalid then return "invalid"
    if tIsStr(v) then return Chr(34) + v + Chr(34)
    if tIsNum(v) then return Str(v).Trim()
    if type(v) = "Boolean" or type(v) = "roBoolean" then
        if v then return "true"
        return "false"
    end if
    return FormatJson(v)
end function

sub tTrue(t as object, v as boolean, message as string)
    tCheck(t, v, message)
end sub

sub tFalse(t as object, v as boolean, message as string)
    tCheck(t, not v, message)
end sub

function tContains(list as object, value as dynamic) as boolean
    for each x in list
        if x = value then return true
    end for
    return false
end function

function tRowIds(rows as object) as object
    out = []
    for each r in rows
        out.Push(r.id)
    end for
    return out
end function

function tFindRow(rows as object, id as string) as dynamic
    for each r in rows
        if r.id = id then return r
    end for
    return invalid
end function
