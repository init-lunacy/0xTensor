"""Generate and verify the two independent screening banks using small exact oracles."""
import argparse
import itertools as it
import json
from fractions import Fraction
from pathlib import Path

LAB = Path(__file__).resolve().parents[1] / "Resources" / "Lab"


def fraction(items, condition):
    items = list(items)
    return Fraction(sum(map(condition, items)), len(items))


def bank():
    rows = []

    def add(question, answer, tool=None):
        row = dict(id=f"screen1-{len(rows)+1:02d}", q=question, answer=str(answer))
        if tool:
            row["tool"] = tool
        rows.append(row)

    add("A sensor lights on every multiple of 4 seconds and every multiple of 7 seconds after startup. Simultaneous signals make one flash. At what second does the 25th flash occur? Do not count startup. Return only the integer.",
        [x for x in range(1, 200) if x % 4 == 0 or x % 7 == 0][24])
    add("A queue initially reads ABCDE from front to back. Move the second person to the back, then swap the first and third people. Repeat that pair of operations a total of 7 times. Return only the final five letters.",
        queue())
    add("A fair coin is tossed five times. Given that at least one adjacent pair of tosses is HH, what is the probability of exactly three heads? Return only a reduced fraction.",
        fraction((s for s in map(''.join, it.product('HT', repeat=5)) if 'HH' in s), lambda s: s.count('H') == 3))
    add("Use Python to count ordered pairs (x,y) with 1 <= x < y <= 45 for which x*y is divisible by 12 but x+y is odd. Return only the integer.",
        sum(x*y % 12 == 0 and (x+y) % 2 for x,y in it.combinations(range(1,46),2)), "Python")
    add("A display shows an integer. Each tick replaces it with its last digit times 7 plus the number left after removing that digit. Starting at 638, what is shown after 9 ticks? Reply with the integer alone.",
        ticks())
    add("Six rooms in a row are numbered 1 through 6. A guard in room 2 moves one room per minute. At each minute every adjacent room is a possible choice. How many distinct 7-move walks end in room 5? Give just the integer.",
        sum(path[-1] == 5 and min(path) >= 1 and max(path) <= 6
            for steps in it.product((-1,1), repeat=7) for path in [list(it.accumulate(steps, initial=2))]))
    add("Five reports have integer scores. The minimum is 4, the maximum is 12, and the mean is 8. Exactly one score occurs twice and the other three occur once each. How many different sorted score lists are possible? Give just the integer.",
        sum(sum(t)==40 and len(set(t))==4 for t in it.combinations_with_replacement(range(4,13),5) if t[0]==4 and t[-1]==12))
    add("A register starts at 2. Read the digits 317246 left to right. For an odd digit multiply the register by that digit, otherwise subtract that digit. After each digit take the least nonnegative remainder modulo 13. Give only the final integer.",
        (2*3*1*7-2-4-6) % 13)

    add("Start with 4 sheets of paper. In each round cut every remaining sheet or piece into 3 pieces, then set aside 2 pieces in total permanently. Perform 5 rounds. How many pieces have not been set aside? Give only the integer.",
        1+3*3**5)
    add("A two-digit decimal number is chosen uniformly from 10 to 99. Given that the product of its digits is even, what is the probability their sum is a multiple of 3? Give only a reduced fraction.",
        fraction((divmod(x,10) for x in range(10,100) if ((x//10)*(x%10))%2==0), lambda d: sum(d)%3==0))
    add("Use Python to count distinct positive integers representable as a*a + b*b with integers 1 <= a <= b <= 20. Give only the count.",
        len({a*a+b*b for a,b in it.combinations_with_replacement(range(1,21),2)}), "Python")
    add("An 8-hour clock displays 1 through 8 cyclically. A fast clock gains 5 minutes per real hour. Both show 7:30 at the start. What does the fast clock show 11 real hours and 12 real minutes later? Use H:MM only.",
        "%d:%02d" % divmod((450 + 672*65//60) % 480,60))
    add("How many contiguous nonempty slices of [4,-2,1,3,-3,2,-1,4] have sum exactly 4? Count positions separately. Answer only with the integer.",
        sum(sum([4,-2,1,3,-3,2,-1,4][a:b])==4 for a,b in it.combinations(range(9),2)))
    add("A lock has four dials each showing a digit from 0 through 4. The sum must be 9 and exactly one dial must show 0. Repeated digits are allowed. How many codes work? Return only the count.",
        sum(sum(d)==9 and d.count(0)==1 for d in it.product(range(5),repeat=4)))
    add("Every red ticket is stamped. Some stamped tickets are expired. No expired ticket is refundable. At least one red ticket is refundable. Must some stamped ticket be unexpired? Return only YES or NO.", "YES")
    add("A loop starts with a=2 and b=5. Seven times it updates both simultaneously to (b, (2*a + b) % 17). What is 10*a+b at the end? Return only the integer.",
        recurrence())
    add("A 4 by 5 grid of unit cells contains rectangles whose sides follow grid lines. How many of these rectangles have area exactly 6 square units? Give only the number.",
        sum((5-h)*(6-w) for h,w in it.product(range(1,5),range(1,6)) if h*w==6))
    add("A science club elects one captain and two equal deputies from 8 people. Jay and Kim cannot serve together. How many outcomes are possible? Return only the integer.",
        3*sum(not {0,1}.issubset(t) for t in it.combinations(range(8),3)))
    add("A lamp has states white, green and violet. Button A cycles white to green to violet to white. Button B swaps green and white, leaving violet unchanged. Starting at green, press ABBABAAB in that order. Reply only with the final color.",
        lamp())
    add("Use Python to count the integers n from 1 to 250 inclusive for which (n*n + 3*n + 1) modulo 11 is either 1 or 5. Reply only with the integer.",
        sum((n*n+3*n+1)%11 in (1,5) for n in range(1,251)), "Python")
    return rows


def queue():
    q = list("ABCDE")
    for _ in range(7):
        q.append(q.pop(1))
        q[0], q[2] = q[2], q[0]
    return ''.join(q)


def ticks():
    n = 638
    for _ in range(9):
        n = 7*(n % 10)+n//10
    return n


def recurrence():
    a,b = 2,5
    for _ in range(7):
        a,b = b,(2*a+b)%17
    return 10*a+b


def lamp():
    n = 1
    for op in "ABBABAAB":
        n = (n+1)%3 if op=="A" else [1,0,2][n]
    return ["white","green","violet"][n]


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--write", action="store_true")
    rows = bank()
    other = sum((json.loads((LAB/f"{name}.json").read_text()) for name in ("pilot","regression","extended")), [])
    assert len(rows) == 20 and len(other) == 114
    for key in ("id","q"):
        assert len({r[key].casefold().strip() for r in rows+other}) == len(rows+other)
    file = LAB/"screening.json"
    if parser.parse_args().write:
        file.write_text(json.dumps(rows,indent=2)+"\n")
    assert json.loads(file.read_text()) == rows
    print([r["answer"] for r in rows])
