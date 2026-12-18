# mk/pkg.mk -- the generic per-package build rule.
#
# Successor to the old rules/Make.pkg_deps, which needed three near-identical
# pattern rules because packages installed into <pkg>/<version>-<compiler-id>/
# directories.  With a single merged prefix there is exactly one rule.
#
# Dependencies are expressed as stamp prerequisites, so -- unlike the old
# .NOTPARALLEL: build -- independent packages can build concurrently.
#
# What the stamp DOES depend on, besides its dependencies: build.sh and every
# patches/*.patch.  A patch added or edited is a change to what is built, and
# the rebuild it triggers meets the A30 guard like any recipe edit.
#
# What the stamp does NOT depend on: the package's version, URL, source mode or
# git ref.  Changing any of those -- 'make LIBMESH_SOURCE=git build' against a
# tree already built from the tarball -- is a silent no-op, because the stamp is
# newer than build.sh and that is all the rule looks at.  Delete the stamp (or
# 'make clean') when changing what is being built rather than how.

define PKG_RULE
$(STAMPS)/$(1).stamp: $$(foreach d,$$(PKG_DEPS_$(1)),$(STAMPS)/$$(d).stamp) $$(PKG_DIR_$(1))build.sh $$(wildcard $$(PKG_DIR_$(1))patches/*.patch) | $(STAMPS) $(LOGS)
	$$(SAY) BUILD '$(1)-$$(PKG_VERSION_$(1))'
	$$(Q)env $$(PKG_ENV) \
	  PKG_NAME='$(1)' \
	  PKG_VERSION='$$(PKG_VERSION_$(1))' \
	  PKG_URL='$$(PKG_URL_$(1))' \
	  PKG_SOURCE='$$(PKG_SOURCE_$(1))' \
	  PKG_GIT_URL='$$(PKG_GIT_URL_$(1))' \
	  PKG_GIT_REF='$$(PKG_GIT_REF_$(1))' \
	  PKG_PATCHES='$$(PKG_PATCHES_$(1))' \
	  PKG_DIR='$$(PKG_DIR_$(1))' \
	  bash '$$(PKG_DIR_$(1))build.sh' > '$(LOGS)/$(1).log' 2>&1 \
	  || { echo "--- $(1) failed; tail of $(LOGS)/$(1).log ---" >&2; \
	       tail -40 '$(LOGS)/$(1).log' >&2; exit 1; }
	$$(Q)touch $$@

# per-package convenience target
.PHONY: $(1)
$(1): $(STAMPS)/$(1).stamp
endef
