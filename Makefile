# Robert's laptop: GNAT 12.3 in /usr/bin, so `make test` is enough.
# If the Ada compiler has another name: make test ADA_DRIVER=gcc-12
GPRBUILD ?= gprbuild
ADA_DRIVER ?= gcc
# Static CLI buffers: default (64 Mi values) or small (1 Mi values).
CAPACITY ?= default
export ADA_DRIVER

.PHONY: all test clean zip

all:
	$(GPRBUILD) -p -P neuralese.gpr -XADA_DRIVER=$(ADA_DRIVER) -XCAPACITY=$(CAPACITY) -XMODE=dev

test:
	$(GPRBUILD) -p -P neuralese.gpr -XADA_DRIVER=$(ADA_DRIVER) -XCAPACITY=$(CAPACITY) -XMODE=test
	$(GPRBUILD) -p -P tests/tests.gpr -XADA_DRIVER=$(ADA_DRIVER)
	./tests/smoke.sh

clean:
	rm -rf obj bin results.txt

zip:
	./tools/make-zip.sh
