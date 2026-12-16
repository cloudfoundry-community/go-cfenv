# gh-release.mk — GitHub release lifecycle verbs (vendorable)
#
#   make tag [TAG=vX]        create + push the annotated release tag
#   make publish [DRAFT=yes] gh release create + upload GH_ASSETS
#   make unpublish TAG=vX    delete the GitHub release (assets included)
#   make untag TAG=vX        delete the tag (local + remote)
#
# Build-agnostic: go-release.mk and bosh-release.mk include it from
# beside themselves and set GH_ASSETS to what they build. Include
# version.mk first (tag derives the next version from it).
#
# PROJECT names the release title. Default: directory name.

_HIDE   ?= _
PROJECT ?= $(notdir $(CURDIR))

# tag pushes, so it must never become the default goal by being the
# first target make sees; the goal is restored at the end of this file.
$(_HIDE)GH_RELEASE_GOAL := $(.DEFAULT_GOAL)

# ── Release lifecycle (tag → publish / unpublish → untag) ─────
# Settings:
#   TAG          Release tag. Explicitly set, it applies to every verb.
#                Unset, each verb resolves what its intent needs: tag
#                derives the NEXT version (build metadata stripped —
#                tags are clean semver); publish takes the nearest
#                EXISTING tag; untag/unpublish refuse to guess and
#                require TAG= on the command line.
#   TAG_REMOTE   Remote for tag/untag. Default: origin
#   DRAFT        DRAFT=yes publishes a draft release.
#   NOTES        Notes file for publish. Default: gh --generate-notes.
#   TAG_NOTES_CMD
#                Command whose stdout becomes the annotated tag body.
#                Empty (default) tags with "Release <TAG>". Set it to
#                `$(MAKE) changelog-assemble` to have changelog.mk's
#                fragments become the tag body — then publish reads them
#                straight back and nothing is hand-edited at release time.
#   GH_ASSETS    Files publish uploads. Default: none (the including
#                snippet sets it; go-release.mk: RELEASE_ROOT/PROJECT-*)
#                (artifacts + their sibling checksum files).
#   DRYRUN       DRYRUN=yes echoes state-changing commands instead.
#
# gh authenticates from the environment (GH_TOKEN/GITHUB_TOKEN or a
# prior `gh auth login`) — credentials never appear on a command line.
# --prerelease derives from an alpha/beta/rc part in the tag — dev.N
# tags can be full releases. Rollback order: unpublish first, then
# untag, so a half-done rollback never orphans the tag.
#
# Notes precedence in publish: NOTES (a file) wins if set; otherwise, if
# the tag carries a body of its own, --notes-from-tag uses it; otherwise
# gh generates notes from the commit log. So a repo using changelog.mk
# gets fragment-derived notes with no extra arguments, and a repo using
# neither is unaffected.

# TAG_PREFIX selects the tag naming scheme. 'v' is the historical default.
# Set 'v-' in repos whose major version has outrun their Go module path:
# Go version-parses a 'vN.Y.Z' tag and refuses it when N>=2 without a
# matching '/vN' module path, but never version-parses 'v-N.Y.Z', so that
# form stays resolvable as a `go get` revision. version.mk parses both.
TAG_PREFIX    ?= v
TAG           ?=
TAG_REMOTE    ?= origin
DRAFT         ?=
NOTES         ?=
TAG_NOTES_CMD ?=
GH_ASSETS     ?=

# Prefix that turns state-changing commands into echoes under DRYRUN=yes
$(_HIDE)DRY := $(if $(filter yes,$(DRYRUN)),@echo "DRYRUN:" )

# Per-verb tag resolution. tag CREATES the next release, so its default
# derives the next version. publish operates on a tag that already
# EXISTS — deriving "next" there is always one release ahead: the moment
# tag has run, next-version points past the tag just created, and a bare
# `make tag && make publish` aborts on --verify-tag having published
# nothing. So publish defaults to the nearest existing tag instead,
# resolved at recipe time (kept lazy) so it also sees a tag created
# earlier in the same invocation. Both stay recursive on purpose — see
# version.mk on why := would freeze pre-bump values.
$(_HIDE)NEXT_TAG    = $(TAG_PREFIX)$($(_HIDE)SEMVER_NOMETA)
# Constrained to the release-tag family, otherwise the nearest tag of any
# kind wins and publish targets whatever happened to be tagged last -- a
# nightly, a checkpoint, a submodule marker. Derived from TAG_PREFIX so
# publish looks for exactly the family tag creates, rather than a second
# knob to keep in step (bump.mk carries its own, BUMP_TAG_MATCH).
$(_HIDE)LAST_TAG    = $(shell git describe --tags --match '$(TAG_PREFIX)[0-9]*' --abbrev=0 2>/dev/null)
$(_HIDE)CREATE_TAG  = $(or $(TAG),$($(_HIDE)NEXT_TAG))
$(_HIDE)PUBLISH_TAG = $(or $(TAG),$($(_HIDE)LAST_TAG))

.PHONY: tag untag publish unpublish

tag:
	@case "$($(_HIDE)CREATE_TAG)" in *0.0.0-unknown) echo "ERROR: no release version: version.mk found no release tag - give TAG=$(TAG_PREFIX)X.Y.Z or VERSION=X.Y.Z" >&2; exit 1;; $(TAG_PREFIX)[0-9]*.[0-9]*.[0-9]*) ;; *) echo "ERROR: '$($(_HIDE)CREATE_TAG)' does not look like a release tag ($(TAG_PREFIX)X.Y.Z[-prerelease])" >&2; exit 1;; esac
ifeq ($(strip $(TAG_NOTES_CMD)),)
	$($(_HIDE)DRY)git tag -a "$($(_HIDE)CREATE_TAG)" -m "Release $($(_HIDE)CREATE_TAG)"
else
	@body=$$($(TAG_NOTES_CMD)) || { echo "ERROR: TAG_NOTES_CMD failed - refusing to tag" >&2; exit 1; }; \
	if [ -z "$$body" ]; then \
		echo "ERROR: TAG_NOTES_CMD produced no output - refusing to tag $($(_HIDE)CREATE_TAG) with empty release notes." >&2; \
		echo "       Add a fragment (make changelog-new), or unset TAG_NOTES_CMD for an untitled release." >&2; \
		exit 1; \
	fi; \
	$(if $(filter yes,$(DRYRUN)), \
		printf 'DRYRUN: git tag -a %s -F - <<EOF\n%s\nEOF\n' "$($(_HIDE)CREATE_TAG)" "$$body", \
		printf '%s\n\n%s\n' "Release $($(_HIDE)CREATE_TAG)" "$$body" | git tag -a "$($(_HIDE)CREATE_TAG)" -F -)
endif
	$($(_HIDE)DRY)git push $(TAG_REMOTE) "refs/tags/$($(_HIDE)CREATE_TAG)"

# Deletion verbs never guess: "whatever is newest" as a default is how a
# typo removes the wrong release. Both demand an explicit TAG.
untag:
	@[ -n "$(TAG)" ] || { echo "ERROR: untag deletes a tag - name it: make untag TAG=vX.Y.Z" >&2; exit 1; }
	@echo "Deleting tag $(TAG) locally and on $(TAG_REMOTE)..."
	-$($(_HIDE)DRY)git tag -d "$(TAG)"
	$($(_HIDE)DRY)git push $(TAG_REMOTE) --delete "refs/tags/$(TAG)"

publish:
	@TAG="$($(_HIDE)PUBLISH_TAG)"; \
	if [ -z "$$TAG" ]; then \
		echo "ERROR: no tag to publish - create one with 'make tag' or pass TAG=vX.Y.Z" >&2; \
		exit 1; \
	fi; \
	PRERELEASE=""; case "$$TAG" in *-alpha*|*-beta*|*-rc*) PRERELEASE="--prerelease";; esac; \
	NOTESARG="--generate-notes"; \
	$(if $(NOTES),NOTESARG="--notes-file $(NOTES)",\
		if [ -n "$$(git tag -l --format='%(contents:body)' "$$TAG" 2>/dev/null | tr -d '[:space:]')" ]; then \
			NOTESARG="--notes-from-tag"; \
		fi); \
	set -- gh release create "$$TAG" --title "$(PROJECT) $$TAG" --verify-tag $$PRERELEASE $(if $(filter yes,$(DRAFT)),--draft) $$NOTESARG $(GH_ASSETS); \
	$(if $(filter yes,$(DRYRUN)),echo "DRYRUN: $$*",echo "+ $$*"; "$$@")

unpublish:
	@[ -n "$(TAG)" ] || { echo "ERROR: unpublish deletes a release - name it: make unpublish TAG=vX.Y.Z" >&2; exit 1; }
	@echo "Release to delete from GitHub:"
	@gh release view "$(TAG)" --json tagName,name,isDraft,assets \
		--jq '"  " + .tagName + "  (" + .name + ")" + (if .isDraft then "  [draft]" else "" end), (.assets[] | "    " + .name)'
	$($(_HIDE)DRY)gh release delete "$(TAG)" --yes

.DEFAULT_GOAL := $($(_HIDE)GH_RELEASE_GOAL)
