.PHONY: build run test clean dmg check benchmark
build:
	./Scripts/build-app.sh
run:
	CONFIGURATION=Release ./Scripts/build-app.sh
	open -a "$(CURDIR)/dist/Blink.app"
test:
	swift test --package-path CorePackage
check:
	./Scripts/check.sh
clean:
	rm -rf .build CorePackage/.build dist
dmg:
	./Scripts/package-dmg.sh
benchmark:
	./Scripts/benchmark.sh

.PHONY: benchmark-images
benchmark-images:
	./Scripts/benchmark-images.sh

.PHONY: xcode
xcode:
	open SwiftView.xcodeproj
