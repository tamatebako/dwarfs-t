# OpenSSL dependency configuration
# Provides libcrypto for checksums (SHA-512/256)

if(DEFINED VCPKG_BUILD AND VCPKG_BUILD)
  # vcpkg mode: use find_package with CONFIG
  find_package(OpenSSL ${LIBCRYPTO_REQUIRED_VERSION} REQUIRED)
  
  # Create alias to match old pkg-config target name
  if(NOT TARGET PkgConfig::LIBCRYPTO)
    add_library(PkgConfig::LIBCRYPTO ALIAS OpenSSL::Crypto)
  endif()
  
  message(STATUS "Using OpenSSL from vcpkg: ${OPENSSL_VERSION}")
else()
  # Fallback to pkg-config (non-vcpkg builds)
  pkg_check_modules(LIBCRYPTO REQUIRED IMPORTED_TARGET libcrypto>=${LIBCRYPTO_REQUIRED_VERSION})
  message(STATUS "Using OpenSSL from pkg-config: ${LIBCRYPTO_VERSION}")
endif()

# Thread support in libcrypto is non-negotiable: the writer pipeline runs
# checksums concurrently across worker threads. A libcrypto configured
# without it (OPENSSL_THREADS undefined — OpenSSL's Configure disables
# threads when LDFLAGS contains "-static", which the vcpkg CRT-static
# toolchains add by default) ships no-op locks and non-atomic refcounts and
# corrupts the heap under concurrent use (tamatebako/tebako#1152). Fail the
# configure instead of shipping the time bomb.
include(CheckCSourceCompiles)

set(_libcrypto_threads_includes "")
if(TARGET OpenSSL::Crypto)
  get_target_property(_libcrypto_threads_includes OpenSSL::Crypto
                      INTERFACE_INCLUDE_DIRECTORIES)
endif()
if(NOT _libcrypto_threads_includes AND DEFINED LIBCRYPTO_INCLUDE_DIRS)
  set(_libcrypto_threads_includes ${LIBCRYPTO_INCLUDE_DIRS})
endif()

set(_libcrypto_saved_required_includes ${CMAKE_REQUIRED_INCLUDES})
set(CMAKE_REQUIRED_INCLUDES ${_libcrypto_threads_includes})
check_c_source_compiles("
#include <openssl/configuration.h>
#if !defined(OPENSSL_THREADS)
#error libcrypto without OPENSSL_THREADS
#endif
int main(void) { return 0; }
" LIBCRYPTO_HAS_THREADS)
set(CMAKE_REQUIRED_INCLUDES ${_libcrypto_saved_required_includes})

if(NOT LIBCRYPTO_HAS_THREADS)
  message(FATAL_ERROR
    "libcrypto was configured without thread support (OPENSSL_THREADS "
    "undefined): its locks are no-ops and its refcounts are non-atomic, "
    "which corrupts the heap under the writer's concurrent checksum "
    "pipeline (tamatebako/tebako#1152). Rebuild OpenSSL with threads "
    "enabled; the bundled vcpkg overlay port patches Configure so the "
    "full-static-binary heuristic no longer disables threads for "
    "archive-only builds.")
endif()
