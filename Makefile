# Run tests
test: standard-test
	./hack/test.sh

build:
	./hack/build.sh

standard-test: standard-route-test standard-podspecworkload-test standard-metrics-test standard-autoscaler-test

standard-route-test:
	cd ./traits/routetrait && make test

standard-podspecworkload-test:
	cd ./workloads/podspecworkload && make test

standard-metrics-test:
	cd ./traits/metricstrait && make test

standard-autoscaler-test:
	cd ./traits/autoscalertrait && make test

check-addon-semver:
	bash ./test/e2e-test/hack/check-semver.sh

# Every addon's definition files have valid docs markers: +if, +if-label and +if-text set together, and deprecated,
# ui-hidden and example-url values the docs can show.
check-addon-markers:
	cd hack/addon-docs && go run . -check -repo ../..


terraform-addon-gen:
	go run hack/addons/terraform/gen.go
