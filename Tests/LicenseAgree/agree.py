import importlib.util, sys
spec = importlib.util.spec_from_file_location("shelf", sys.argv[1])
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
for n in open(sys.argv[2]).read().split("\n")[:-1]:
    print(f"{n}\t{m.license_group(n)}")
