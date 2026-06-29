# *****************************************************************************
# Project protobuf
# *****************************************************************************
project(protobuf)

if(APPLE)
	set(CMAKE_CXX_STANDARD 11)
endif(APPLE)

# Patch protobuf-config-version.cmake before find_package runs.
# Root cause: the file has an unconditional CMAKE_SIZEOF_VOID_P check that sets
# PACKAGE_VERSION_UNSUITABLE=TRUE when cmake is initialized without vcvarsall x64
# (e.g. VS Insiders + Ninja auto-detecting 32-bit host), even though no version
# was requested. Guard it so the check only runs when a version is explicitly given.
set(_pb_ver_cmake
    "${VCPKG_INSTALLED_DIR}/${VCPKG_TARGET_TRIPLET}/share/protobuf/protobuf-config-version.cmake")
if(EXISTS "${_pb_ver_cmake}")
    file(READ "${_pb_ver_cmake}" _pb_ver_content)
    string(FIND "${_pb_ver_content}" "if(PACKAGE_FIND_VERSION AND CMAKE_SIZEOF_VOID_P" _pb_already_patched)
    if(_pb_already_patched EQUAL -1)
        string(REPLACE
            "if(CMAKE_SIZEOF_VOID_P AND \"@CMAKE_SIZEOF_VOID_P@\")"
            "if(PACKAGE_FIND_VERSION AND CMAKE_SIZEOF_VOID_P AND \"@CMAKE_SIZEOF_VOID_P@\")"
            _pb_ver_content "${_pb_ver_content}")
        string(REPLACE
            "if(CMAKE_SIZEOF_VOID_P AND \"8\")"
            "if(PACKAGE_FIND_VERSION AND CMAKE_SIZEOF_VOID_P AND \"8\")"
            _pb_ver_content "${_pb_ver_content}")
        file(WRITE "${_pb_ver_cmake}" "${_pb_ver_content}")
        message(STATUS "Patched protobuf-config-version.cmake (CMAKE_SIZEOF_VOID_P guard)")
    endif()
    unset(_pb_ver_content)
endif()
unset(_pb_ver_cmake)
unset(_pb_already_patched)

find_package(protobuf CONFIG REQUIRED)
find_package(Threads)

set(OTCLIENT_PROTOC_EXECUTABLE)
if(TARGET protobuf::protoc)
	get_target_property(OTCLIENT_PROTOC_EXECUTABLE protobuf::protoc IMPORTED_LOCATION_RELEASE)
	if(NOT OTCLIENT_PROTOC_EXECUTABLE)
		get_target_property(OTCLIENT_PROTOC_EXECUTABLE protobuf::protoc IMPORTED_LOCATION)
	endif()
elseif(Protobuf_PROTOC_EXECUTABLE)
	set(OTCLIENT_PROTOC_EXECUTABLE ${Protobuf_PROTOC_EXECUTABLE})
elseif(PROTOBUF_PROTOC_EXECUTABLE)
	set(OTCLIENT_PROTOC_EXECUTABLE ${PROTOBUF_PROTOC_EXECUTABLE})
endif()

if(OTCLIENT_PROTOC_EXECUTABLE AND EXISTS "${OTCLIENT_PROTOC_EXECUTABLE}")
	message(STATUS "Found Protobuf Compiler: ${OTCLIENT_PROTOC_EXECUTABLE}")
else()
	message(FATAL_ERROR "Could not find Protobuf Compiler")
endif()

if(protobuf_FOUND OR PROTOBUF_FOUND OR Protobuf_FOUND)

	include_directories(${PROTOBUF_INCLUDE_DIRS})

	file(GLOB ProtoFiles
		"${CMAKE_CURRENT_SOURCE_DIR}/**/*.proto"
		"${CMAKE_CURRENT_SOURCE_DIR}/*.proto"
	)

	if (MSVC)
		if(CMAKE_BUILD_TYPE STREQUAL "Debug")
			string(REPLACE "/Zi" "/Z7" CMAKE_CXX_FLAGS_DEBUG "${CMAKE_CXX_FLAGS_DEBUG}")
			string(REPLACE "/Zi" "/Z7" CMAKE_C_FLAGS_DEBUG "${CMAKE_C_FLAGS_DEBUG}")
		elseif(CMAKE_BUILD_TYPE STREQUAL "Release")
			string(REPLACE "/Zi" "/Z7" CMAKE_CXX_FLAGS_RELEASE "${CMAKE_CXX_FLAGS_RELEASE}")
			string(REPLACE "/Zi" "/Z7" CMAKE_C_FLAGS_RELEASE "${CMAKE_C_FLAGS_RELEASE}")
		elseif(CMAKE_BUILD_TYPE STREQUAL "RelWithDebInfo")
			string(REPLACE "/Zi" "/Z7" CMAKE_CXX_FLAGS_RELWITHDEBINFO "${CMAKE_CXX_FLAGS_RELWITHDEBINFO}")
			string(REPLACE "/Zi" "/Z7" CMAKE_C_FLAGS_RELWITHDEBINFO "${CMAKE_C_FLAGS_RELWITHDEBINFO}")
		endif()

		if (BUILD_STATIC_LIBRARY)
			add_library(${PROJECT_NAME} STATIC ${ProtoFiles})
			set_property(TARGET ${PROJECT_NAME} PROPERTY MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")
		else()
			add_library(${PROJECT_NAME} ${ProtoFiles})
			set_property(TARGET ${PROJECT_NAME} PROPERTY MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>DLL")
		endif()

		target_compile_options(${PROJECT_NAME} PRIVATE /FS)
		set_target_properties(${PROJECT_NAME} PROPERTIES COMPILE_PDB_NAME ${PROJECT_NAME})
	else()
		add_library(${PROJECT_NAME} ${ProtoFiles})
	endif()

	target_link_libraries(${PROJECT_NAME}
		PUBLIC
			protobuf::libprotobuf
	)
	target_compile_definitions(${PROJECT_NAME} PUBLIC _DISABLE_VECTOR_ANNOTATION _DISABLE_STRING_ANNOTATION)
	target_include_directories(${PROJECT_NAME} PUBLIC ${CMAKE_CURRENT_BINARY_DIR})

	set(PROTOBUF_GENERATE_DEPENDENCIES)
	if(TARGET protobuf::protoc)
		list(APPEND PROTOBUF_GENERATE_DEPENDENCIES $<TARGET_FILE:protobuf::protoc>)
	elseif(OTCLIENT_PROTOC_EXECUTABLE)
		list(APPEND PROTOBUF_GENERATE_DEPENDENCIES ${OTCLIENT_PROTOC_EXECUTABLE})
	endif()

	if(CMAKE_BASE_NAME STREQUAL "em++")
		set(CMAKE_CXX_FLAGS "${CMAKE_CXX_FLAGS} -pthread")
	endif()

	protobuf_generate(TARGET ${PROJECT_NAME} LANGUAGE cpp DEPENDENCIES ${PROTOBUF_GENERATE_DEPENDENCIES})
endif(PROTOBUF_FOUND)
