find_program(Protobuf_PROTOC_EXECUTABLE NAMES protoc PATHS "${CMAKE_CURRENT_LIST_DIR}/../../../@HOST_TRIPLET@/tools/protobuf" NO_DEFAULT_PATH)

# Filter out empty VERSION argument that triggers semver incompatibility
set(_protobuf_args_filtered ${ARGS})
list(FIND _protobuf_args_filtered "VERSION" _version_idx)
if(_version_idx GREATER -1)
    math(EXPR _version_val_idx "${_version_idx} + 1")
    list(GET _protobuf_args_filtered ${_version_val_idx} _version_val)
    if(_version_val STREQUAL "")
        list(REMOVE_AT _protobuf_args_filtered ${_version_val_idx})
        list(REMOVE_AT _protobuf_args_filtered ${_version_idx})
    endif()
    unset(_version_val)
    unset(_version_val_idx)
endif()
unset(_version_idx)

_find_package(${_protobuf_args_filtered} CONFIG)
