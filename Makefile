# The contract agent-runner expects from every repo: setup, check, preview.
#
# This is Flutter, so runs happen natively on the MacBook rather than in
# Docker: Android in a container is a huge, slow image, and iOS is impossible
# outside macOS.

.PHONY: setup check lint format preview screenshots

setup:
	flutter pub get

# The gate an agent must pass before handing over. The analyzer has had zero
# warnings since 2026-09-25, so any new warning fails the step: it is cheaper to
# fix it when it is introduced than to let warnings pile up.
check:
	flutter analyze --fatal-infos
	@if [ -d test ]; then flutter test; \
	 else echo "No test/ directory: nothing to run. The gate is weak."; fi

# On top of the analyzer, checks the formatting of the whole repo. It fails
# today because most files have never been through the formatter.
lint:
	flutter analyze --fatal-infos
	dart format --set-exit-if-changed --output=none .

# Formats only what you touched. `dart format .` would rewrite most of the
# repo and turn any change into an unreadable diff.
format:
	@git diff --name-only --diff-filter=ACM HEAD | grep '\.dart$$' | xargs -r dart format

# Regenerates the README screenshots and banners in docs/screenshots from demo
# data. The banners need Pillow (pip install pillow).
screenshots:
	flutter test --dart-define=SCREENSHOTS=true test/screenshots_test.dart
	python3 scripts/screenshot_banner.py

# Uploading to TestFlight or the internal track needs signing, credentials and
# several minutes, and store publication goes through a review that takes days.
# None of that is a worker's job: it is done from the release machine.
preview:
	@echo "This repo has no automatic preview. TestFlight uploads are started by hand."
