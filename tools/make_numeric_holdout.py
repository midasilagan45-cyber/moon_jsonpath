#!/usr/bin/env python3
"""Independent RFC 9535 selector/range and exact dyadic comparison oracle.
Python slices (step=0 handled by the RFC), exact decimal fractions, scalar
types, and Python binary64 bits are independent of the MoonBit parser.
Fixed seed 2026122512.
"""
from decimal import Decimal, localcontext
import json
import random
import math
import struct
from pathlib import Path

RNG=random.Random(2026122512)
LIMIT=2**53-1
RANGE=[-LIMIT,-LIMIT+1,-2**32,-2**31-1,-2**31,-31,-9,-2,-1,0,1,2,9,31,2**31-1,2**31,2**32,LIMIT-1,LIMIT]
OPS=["==","!=","<","<=",">",">="]


def q(x):return json.dumps(x,ensure_ascii=False,separators=(",",":"))
def doc(x):return q(q(x))
def ix(n):return "" if n is None else str(n)
def paths(rows,prefix="$"):return [f"{prefix}[{i}]" for i in rows]


def selector():
    if RNG.random()<.35:
        n=RNG.choice(RANGE)
        return str(n),("index",n)
    a,b,c=[RNG.choice(RANGE+[None,None,None]) for _ in range(3)]
    syntax=ix(a)+":"+ix(b)
    if c is not None or RNG.random()<.6:syntax+=":"+ix(c)
    return syntax,("slice",a,b,c)


def select(spec,n):
    if spec[0]=="index":
        i=spec[1]
        if i<0:i+=n
        return [i] if 0<=i<n else []
    a,b,c=spec[1:]
    return [] if c==0 else list(range(n))[slice(a,b,c)]


def slice_tests():
    out=[]
    for i in range(96):
        n=RNG.randrange(12)
        values=list(range(n))
        out += ["///|",f'test "independent exact index and slice {i:03}" {{',f"  let d=@json.parse({doc([values])})"]
        for _ in range(5):
            sels=[selector() for _ in range(RNG.randrange(1,5))]
            query="$[0]["+",".join(s[0] for s in sels)+"]"
            selected=[x for s in sels for x in select(s[1],n)]
            selected_values=[Json_num(values[x]) for x in selected]
            first="None" if not selected else f"Some({selected_values[0]})"
            out += [
                f"  assert_eq(@jsonpath.query_paths({q(query)},d),{q(paths(selected,'$[0]'))})",
                f"  assert_eq(@jsonpath.query_values({q(query)},d),[{','.join(selected_values)}])",
                f"  assert_eq(@jsonpath.query_first({q(query)},d),{first})",
                f"  assert_eq(@jsonpath.exists({q(query)},d),{str(bool(selected)).lower()})",
            ]
        out += ["}",""]
    return out


def Json_num(x):return f"Json::number({x})"


def num(x):return type(x) in (int,float)
def compare(a,b,op):
    equal=(a==b) if num(a) and num(b) else type(a)==type(b) and a==b
    less=num(a) and num(b) and a<b
    greater=num(a) and num(b) and a>b
    return {"==":equal,"!=":not equal,"<":less,"<=":less or equal,">":greater,">=":greater or equal}[op]


def dyadic():
    k=RNG.randrange(16)
    n=RNG.choice(RANGE) if RNG.random()<.5 else RNG.randrange(-100000000,100000000)
    return Decimal(n)/(Decimal(2)**k)


def numeric_tests():
    out=[]
    with localcontext() as ctx:
        ctx.prec=90
        for i in range(96):
            target=dyadic()
            if i%12==0:target=Decimal("-0")
            exp=RNG.randint(-12,12)
            coeff=target.scaleb(-exp)
            lit=format(coeff,"f")
            if RNG.random()<.75:lit+=RNG.choice(["e","E"])+(f"+{exp}" if exp>=0 and RNG.random()<.5 else str(exp))
            else:lit=format(target,"f")
            if "e" in lit.lower() and RNG.random()<.6:
                a,b=lit.lower().split("e")
                sign=b[0] if b[0] in "+-" else ""
                lit=a+"E"+sign+"0"*RNG.randrange(8)+b[len(sign):]
            value=float(target)
            data=[value,0,-value,float(dyadic()),float(dyadic()),None,False,True,str(value)]
            out += ["///|",f'test "independent interoperable numeric comparison {i:03}" {{',f"  let d=@json.parse({doc(data)})"]
            for op in OPS:
                rev=RNG.random()<.5
                query=f"$[?{lit}{op}@]" if rev else f"$[?@{op}{lit}]"
                selected=[j for j,x in enumerate(data) if compare(value,x,op)] if rev else [j for j,x in enumerate(data) if compare(x,value,op)]
                out.append(f"  assert_eq(@jsonpath.query_paths({q(query)},d),{q(paths(selected))})")
            out += ["}",""]
    return out


def invalid_tests():
    out=["///|","fn numeric_holdout_rejected(text : String) -> Bool {",
         "  try { ignore(@jsonpath.parse(text)); false } catch { _ => true }","}",""]
    for i in range(40):
        v=RNG.choice([-1,1])*(LIMIT+RNG.randrange(1,1000000))
        n=RNG.randrange(1,100000)
        texts=[f"$[{v}]",f"$[{v}:]",f"$[:{v}]",f"$[::{v}]",f"$[{n}.0]",f"$[{n}E+0]",f"$[?@==0{n}]",f"$[?@=={n}e-]"]
        out += ["///|",f'test "independent invalid numeric selector or literal {i:03}" {{']
        for text in texts:out.append(f"  assert_true(numeric_holdout_rejected({q(text)}))")
        out += ["}",""]
    return out


def cancellation_tests():
    out=[]
    ns=[30000,32767,65535,65536,99000,99998,99999,100000,100001,100023,150000,180000]
    coeffs=["1","125","25","3125","775","5"]
    for i,n in enumerate(ns*2):
        coeff=RNG.choice(coeffs)
        val=float(Decimal(coeff).scaleb(1-len(coeff)))
        neg=i%3==0
        if neg:val=-val
        sign="-" if neg else ""
        if i<len(ns):
            prefix=sign+"0."
            suffix=coeff+"e+"+str(n+1)
        else:
            prefix=sign+coeff
            suffix="E-"+str(n+len(coeff)-1)
        data=[val,0,-val,val/2,val*2,None,True]
        out += [
           "///|",f'test "independent long exact cancellation {i:03}" {{',
           f'  let literal={q(prefix)} + "0".repeat({n}) + {q(suffix)}',
           f"  let d=@json.parse({doc(data)})",
        ]
        for op in OPS:
            selected=[j for j,x in enumerate(data) if compare(x,val,op)]
            out.append(f'  assert_eq(@jsonpath.query_paths("$[?@{op}"+literal+"]",d),{q(paths(selected))})')
        out += ["}",""]
    return out


def float_policy_tests():
    # The current library exposes Double through typed callbacks. These
    # characterize its intended binary64 policy without calling all the
    # out-of-I-JSON spellings mandatory RFC behavior.
    texts=["-0","-0.0","-0e0","0","1e400","-1e400","1e-400","-1e-400",
           "5e-324","-5e-324","2e-324","3e-324",
           "2.2250738585072014e-308","2.225073858507201e-308",
           "1.7976931348623157e308","1.7976931348623159e308",
           "9007199254740993","-9007199254740993",
           "1.00000000000000011102230246251565404236316680908203125"]
    for _ in range(48):
        bits=RNG.randrange(1<<64)
        value=struct.unpack(">d",bits.to_bytes(8,"big"))[0]
        if math.isfinite(value):texts.append(repr(value))
    out=["///|","fn numeric_holdout_bits(text : String, bits : Int64) -> Unit raise {",
         "  let registry=@jsonpath.FuncRegistry::default()",
         "  registry.register(\"same_bits\",[@jsonpath.FuncType::ValueType],@jsonpath.FuncType::LogicalType,fn(args){",
         "    @jsonpath.FuncValue::Logical(match args[0] {",
         "      @jsonpath.FuncValue::Value(Some(Json::Number(d,..))) => d.reinterpret_as_int64() == bits",
         "      _ => false",
         "    })",
         "  })",
         '  assert_eq(@jsonpath.query_paths("$[?same_bits("+text+")]",Json::array([Json::null()]),registry~),["$[0]"],msg=text)',
         "}",""]
    for i,text in enumerate(texts):
        bits=struct.unpack(">q",struct.pack(">d",float(text)))[0]
        out += ["///|",f'test "independent binary64 literal policy {i:03}" {{',f"  numeric_holdout_bits({q(text)},{bits}L)","}",""]
    return out,len(texts)


def main():
    bits,n=float_policy_tests()
    lines=slice_tests()+numeric_tests()+invalid_tests()+cancellation_tests()+bits
    Path("generated_numeric_holdout_test.mbt").write_text("\n".join(lines),encoding="utf-8")
    print(f"seed=2026122512 groups={96+96+40+24+n} assertions={96*5*4+96*6+40*8+24*6+n}; selector=96 comparison=96 invalid=40 cancellation=24 binary64_policy={n}")


if __name__=="__main__":main()
