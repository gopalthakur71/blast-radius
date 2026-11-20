import sys

total = {}
errors ={}

for line in sys.stdin:
    if "HTTP/1.1" in line:
        parts = line.split()
        minute = parts[2][:5]
        if minute not in total:
            total[minute] = 0
            errors[minute] = 0
        total[minute] +=1
        if parts[11].startswith("5"):
            errors[minute] += 1
            



for minute in total:
    print(f"{minute} 5xx={errors[minute]} total={total[minute]}")

