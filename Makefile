# Robert's laptop: GNAT 12.3 in /usr/bin, so `make test` is enough.
# If the Ada compiler has another name: make test ADA_DRIVER=gcc-12
GPRBUILD ?= gprbuild
ADA_DRIVER ?= gcc
export ADA_DRIVER

.PHONY: all test clean zip

all:
	$(GPRBUILD) -p -P neuralese.gpr -XADA_DRIVER=$(ADA_DRIVER) -XMODE=dev

test:
	$(GPRBUILD) -p -P neuralese.gpr -XADA_DRIVER=$(ADA_DRIVER) -XMODE=test
	$(GPRBUILD) -p -P tests/tests.gpr -XADA_DRIVER=$(ADA_DRIVER)
	./tests/smoke.sh

clean:
	rm -rf obj bin results.txt

zip:
	./tools/make-zip.sh
