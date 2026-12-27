#[==[.rst:
Deploy
------

Gathering what a built or an installed binary needs to run, and putting it
beside the binary. Windows is done after a build and every platform can be done
during an install.

.. warning::
   This module depends on ``qmcorecmd`` after installation.
#]==]
if(NOT QMSETUP_CORECMD_EXECUTABLE)
    message(FATAL_ERROR "QMSETUP_CORECMD_EXECUTABLE not defined. Add find_package(qmsetup) to CMake first.")
endif()

#[==[.rst:
.. cmake:variable:: QMSETUP_APPLOCAL_DEPS_PATHS

  Library search paths that :command:`qm_win_applocal_deps` and :command:`qm_deploy_directory` add
  to their own. A relative path is resolved against ``CMAKE_SOURCE_DIR``. Empty by default.

.. cmake:variable:: QMSETUP_APPLOCAL_DEPS_PATHS_<CONFIG>

  Replaces :variable:`QMSETUP_APPLOCAL_DEPS_PATHS` if ``CMAKE_BUILD_TYPE`` is ``<CONFIG>`` and the
  list is not empty. ``_DEBUG`` and ``_RELEASE`` default to :variable:`QMSETUP_APPLOCAL_DEPS_PATHS`,
  and ``_RELWITHDEBINFO`` and ``_MINSIZEREL`` default to ``_RELEASE``.
#]==]
if(NOT DEFINED QMSETUP_APPLOCAL_DEPS_PATHS)
    set(QMSETUP_APPLOCAL_DEPS_PATHS)
endif()

if(NOT DEFINED QMSETUP_APPLOCAL_DEPS_PATHS_DEBUG)
    set(QMSETUP_APPLOCAL_DEPS_PATHS_DEBUG ${QMSETUP_APPLOCAL_DEPS_PATHS})
endif()

if(NOT DEFINED QMSETUP_APPLOCAL_DEPS_PATHS_RELEASE)
    set(QMSETUP_APPLOCAL_DEPS_PATHS_RELEASE ${QMSETUP_APPLOCAL_DEPS_PATHS})
endif()

if(NOT DEFINED QMSETUP_APPLOCAL_DEPS_PATHS_RELWITHDEBINFO)
    set(QMSETUP_APPLOCAL_DEPS_PATHS_RELWITHDEBINFO ${QMSETUP_APPLOCAL_DEPS_PATHS_RELEASE})
endif()

if(NOT DEFINED QMSETUP_APPLOCAL_DEPS_PATHS_MINSIZEREL)
    set(QMSETUP_APPLOCAL_DEPS_PATHS_MINSIZEREL ${QMSETUP_APPLOCAL_DEPS_PATHS_RELEASE})
endif()

include_guard(DIRECTORY)

include("${QMSETUP_MODULES_DIR}/modules/private/QtPlugins.cmake")

#[==[.rst:
.. cmake:command:: qm_win_applocal_deps

  Automatically copy dependencies for Windows Executables after build.

  .. code-block:: cmake

    qm_win_applocal_deps(<target>
        [CUSTOM_TARGET <target>]
        [FORCE] [VERBOSE]
        [EXTRA_SEARCHING_PATHS <path...>]
        [OUTPUT_DIR <dir>]
        [EXCLUDE <pattern...>]
    )

  Does nothing where the platform is not Windows, so a call needs no guard
  around it.

  .. seealso:: :cmake:command:`qm_deploy_directory`, for the same thing done
     while installing rather than after building.
#]==]
function(qm_win_applocal_deps _target)
    if(NOT WIN32)
        return()
    endif()

    set(options FORCE VERBOSE)
    set(oneValueArgs CUSTOM_TARGET OUTPUT_DIR)
    set(multiValueArgs EXTRA_SEARCHING_PATHS EXCLUDE)
    cmake_parse_arguments(FUNC "${options}" "${oneValueArgs}" "${multiValueArgs}" ${ARGN})

    # Get output directory and deploy target
    set(_out_dir)
    set(_deploy_target)

    if(FUNC_CUSTOM_TARGET)
        set(_deploy_target ${FUNC_CUSTOM_TARGET})

        if(NOT TARGET ${_deploy_target})
            add_custom_target(${_deploy_target})
        endif()
    else()
        set(_deploy_target ${_target})
    endif()

    if(FUNC_OUTPUT_DIR)
        set(_out_dir ${FUNC_OUTPUT_DIR})
    else()
        set(_out_dir "$<TARGET_FILE_DIR:${_target}>")
    endif()

    if(NOT _out_dir)
        message(FATAL_ERROR "qm_win_applocal_deps: cannot determine output directory.")
    endif()

    # Prepare command
    set(_args)

    if(FUNC_FORCE)
        list(APPEND _args -f)
    endif()

    if(FUNC_VERBOSE)
        list(APPEND _args -V)
    endif()

    # Add extra searching paths
    foreach(_item IN LISTS FUNC_EXTRA_SEARCHING_PATHS)
        list(APPEND _args "-L${_item}")
    endforeach()

    # Add global extra searching paths
    if(CMAKE_BUILD_TYPE)
        string(TOUPPER ${CMAKE_BUILD_TYPE} _build_type_upper)

        if(QMSETUP_APPLOCAL_DEPS_PATHS_${_build_type_upper})
            foreach(_item IN LISTS QMSETUP_APPLOCAL_DEPS_PATHS_${_build_type_upper})
                get_filename_component(_item ${_item} ABSOLUTE BASE_DIR ${CMAKE_SOURCE_DIR})
                list(APPEND _args "-L${_item}")
            endforeach()
        elseif(QMSETUP_APPLOCAL_DEPS_PATHS)
            foreach(_item IN LISTS QMSETUP_APPLOCAL_DEPS_PATHS)
                get_filename_component(_item ${_item} ABSOLUTE BASE_DIR ${CMAKE_SOURCE_DIR})
                list(APPEND _args "-L${_item}")
            endforeach()
        endif()
    else()
        foreach(_item IN LISTS QMSETUP_APPLOCAL_DEPS_PATHS)
            get_filename_component(_item ${_item} ABSOLUTE BASE_DIR ${CMAKE_SOURCE_DIR})
            list(APPEND _args "-L${_item}")
        endforeach()
    endif()

    foreach(_item IN LISTS FUNC_EXCLUDE)
        list(APPEND _args -e ${_item})
    endforeach()

    list(APPEND _args "$<TARGET_FILE:${_target}>")

    # Made first, and on its own, since a working directory applies to every
    # command of the one it is given to and would be entered before this ran.
    # The default output directory is the one the target was built into and is
    # always there, but an OUTPUT_DIR of the caller's own need not be, and a
    # working directory that does not exist stops the build.
    add_custom_command(TARGET ${_deploy_target} POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E make_directory ${_out_dir}
        VERBATIM
    )

    add_custom_command(TARGET ${_deploy_target} POST_BUILD
        COMMAND ${QMSETUP_CORECMD_EXECUTABLE} deploy ${_args}
        WORKING_DIRECTORY ${_out_dir}
        VERBATIM
    )
endfunction()

#[==[.rst:
.. cmake:command:: qm_deploy_directory

  Add a deploy command when installing the project. Not for a debug build.

  .. code-block:: cmake

    qm_deploy_directory(<install_dir>
        [FORCE] [STANDARD] [VERBOSE]
        [LIBRARY_DIR <dir>]
        [EXTRA_LIBRARIES <path>...]
        [EXTRA_PLUGIN_PATHS <path>...]
        [EXTRA_SEARCHING_PATHS <path>...]
        [EXCLUDE <regex>...]

        [PLUGINS <plugin>...]
        [QT_PLUGINS] [QT_PLUGINS_EXCLUDE <plugin>...] [QT_PLUGINS_EXCLUDE_MODULES <module>...]
        [QT_PLUGINS_PLATFORMS <platform>...]
        [PLUGIN_DIR <dir>]

        [QML <qml>...]
        [QML_DIR <dir>]

        [COMMENT <comment>]
    )

  A relative ``<install_dir>`` is relative to the install prefix, and a relative
  ``LIBRARY_DIR``, ``PLUGIN_DIR`` or ``QML_DIR`` is relative to ``<install_dir>``. Both are
  resolved while installing, so that ``cmake --install --prefix`` moves the deployment with
  the other install rules. ``"${CMAKE_INSTALL_PREFIX}"`` is the prefix of the configuration
  and does not follow ``--prefix``. ``.`` is the install prefix itself.

  ``PLUGINS``
    Plugins, in format of ``<category>/<name>``, looked for in the plugin directory of Qt
    and in ``EXTRA_PLUGIN_PATHS``. A plugin is not required to be one of Qt.
  ``QT_PLUGINS``
    Also deploys the Qt plugins of every Qt module that the deployment requires, as
    ``qm_get_qt_plugins`` lists them. The modules are worked out
    while installing, from the binaries under ``<install_dir>`` and what they require. Each
    plugin is then resolved by itself, as windeployqt does, and a plugin that requires a further
    module brings that module and its plugins.
  ``QT_PLUGINS_EXCLUDE``
    Plugins, as ``<category>/<name>``, that ``QT_PLUGINS`` leaves out. ``PLUGINS`` is not
    affected.
  ``QT_PLUGINS_EXCLUDE_MODULES``
    Qt modules without the prefix, such as ``Qml`` and ``Quick``. ``QT_PLUGINS`` leaves out a
    plugin that requires one of them, and therefore the modules that only that plugin requires.
  ``QT_PLUGINS_PLATFORMS``
    The platforms, such as ``windows``, ``cocoa`` and ``xcb``, whose platform plugins
    ``QT_PLUGINS`` deploys, in place of those that Qt names. Required with a Qt older than 6.9.
  ``PLUGIN_DIR``
    Qt plugins destination, ``plugins`` by default
  ``EXTRA_PLUGIN_PATHS``
    Extra Qt plugins searching paths
  ``QML``
    Qt qml directories
  ``QML_DIR``
    Qt qml destination, ``qml`` by default
  ``LIBRARY_DIR``
    Library destination, ``bin`` on Windows and ``lib`` on other systems by default
  ``EXTRA_LIBRARIES``
    Extra library names list to deploy
  ``EXTRA_SEARCHING_PATHS``
    Extra library searching paths
  ``EXCLUDE``
    Regular expressions for dependencies to skip. A dependency is skipped if its
    path, written with forward slashes, contains a match, and the libraries that
    only that dependency requires are skipped with it. Leading and trailing blanks
    of an expression are not preserved.

  ``QT_PLUGINS`` supports Qt 6.9 or later, which describes the plugin types of each module
  and the platform plugins of the platform in the module descriptions that it installs. With
  an older Qt 6, the caller confirms that its module descriptions list ``plugin_types``, sets
  ``QT6_INSTALL_DESCRIPTIONSDIR`` to their directory, usually ``modules``, and names the
  platforms with ``QT_PLUGINS_PLATFORMS``.
  Nothing is left out by default. windeployqt leaves out more by default, and the same choice
  is ``QT_PLUGINS_EXCLUDE_MODULES Qml Quick`` for a program without QML, so that the input
  context of the virtual keyboard does not bring Qt Quick along, and
  ``QT_PLUGINS_EXCLUDE tls/qopensslbackend generic/qinsighttracker``. The first of these two
  plugins loads OpenSSL at run time, which the deployment does not bring along.

  What it gathers is the release flavour of everything, and that is decided in
  the scripts underneath rather than here. A plugin is looked for by the name it
  was given, so ``iconengines/qsvgicon`` finds ``qsvgicon.dll`` and never
  ``qsvgicond.dll``, and a debug build beside a release one is turned down on
  sight. Unix leaves out anything whose name carries ``debug``, which is how a
  macOS framework spells its debug library.

  So nothing stops this being called in a debug build, and what it leaves is a
  release deployment. Nothing here reads the configuration, and the note above is
  the whole of the enforcement.

  ``QML`` is the one thing here that cannot be asked for without a Qt, the
  modules being named relative to a directory only qmake can say where is.
  ``PLUGINS`` given ``EXTRA_PLUGIN_PATHS`` never reaches qmake.

  .. note::
     Where qmake is wanted it has to be found first, which
     :cmake:command:`qm_find_qt` with any component is the short way to. A call
     that needs it and does not have it stops with an error saying so.

  ``EXTRA_LIBRARIES`` is matched against what is on disk while the project is
  being read, so it names neither a target of this build nor a generator
  expression.

  On Linux and macOS, a file under ``<install_dir>`` is processed if it is an
  executable, a shared library, or a loadable bundle, regardless of its
  permissions. Relocatable objects, static archives, and separate debug files
  are skipped. The deployed binaries receive execute permission if
  :variable:`QMSETUP_FORCE_EXECUTABLE_PERMISSIONS` is on.
#]==]
function(qm_deploy_directory _install_dir)
    set(options FORCE STANDARD VERBOSE QT_PLUGINS)
    set(oneValueArgs LIBRARY_DIR PLUGIN_DIR QML_DIR COMMENT)
    set(multiValueArgs EXTRA_PLUGIN_PATHS PLUGINS QML EXTRA_SEARCHING_PATHS EXTRA_LIBRARIES EXCLUDE
        QT_PLUGINS_EXCLUDE QT_PLUGINS_EXCLUDE_MODULES QT_PLUGINS_PLATFORMS)
    cmake_parse_arguments(FUNC "${options}" "${oneValueArgs}" "${multiValueArgs}" ${ARGN})

    # Get qmake
    if((FUNC_PLUGINS OR FUNC_QML OR FUNC_QT_PLUGINS) AND NOT DEFINED QT_QMAKE_EXECUTABLE)
        if(TARGET Qt${QT_VERSION_MAJOR}::qmake)
            qm_get_executable_location(Qt${QT_VERSION_MAJOR}::qmake _qmake_path)
            set(QT_QMAKE_EXECUTABLE "${_qmake_path}" CACHE FILEPATH "Path to qmake executable" FORCE)
        elseif((FUNC_PLUGINS AND NOT FUNC_EXTRA_PLUGIN_PATHS) OR FUNC_QML OR FUNC_QT_PLUGINS)
            message(FATAL_ERROR "qm_deploy_directory: qmake not defined. Add find_package(Qt5 COMPONENTS Core) to CMake to enable.")
        endif()
    endif()

    # The metadata of Qt that the plugins are worked out from, read while installing
    if(FUNC_QT_PLUGINS)
        _qm_qt_plugin_dirs(_qt_metadata qm_deploy_directory)
    endif()

    # Set values, resolved while installing
    qm_set_value(_lib_dir FUNC_LIBRARY_DIR "${QMSETUP_SHARED_LIBRARY_CATEGORY}")
    qm_set_value(_plugin_dir FUNC_PLUGIN_DIR "plugins")
    qm_set_value(_qml_dir FUNC_QML_DIR "qml")

    # Prepare commands. The directories precede these arguments in the command of the install
    # rule.
    set(_args
        -m "${QMSETUP_CORECMD_EXECUTABLE}"
    )
    set(_searching_paths)

    if(QT_QMAKE_EXECUTABLE)
        list(APPEND _args --qmake "${QT_QMAKE_EXECUTABLE}")
    endif()

    # Add Qt plugins
    foreach(_item IN LISTS FUNC_PLUGINS)
        list(APPEND _args --plugin "${_item}")
    endforeach()

    # Add QML modules
    foreach(_item IN LISTS FUNC_QML)
        list(APPEND _args --qml "${_item}")
    endforeach()

    # Add extra plugin paths
    foreach(_item IN LISTS FUNC_EXTRA_PLUGIN_PATHS)
        list(APPEND _args --extra "${_item}")
    endforeach()

    # Add extra searching paths
    foreach(_item IN LISTS FUNC_EXTRA_SEARCHING_PATHS)
        get_filename_component(_item ${_item} ABSOLUTE)
        list(APPEND _searching_paths ${_item})
    endforeach()

    # Add global extra searching paths
    if(CMAKE_BUILD_TYPE)
        string(TOUPPER ${CMAKE_BUILD_TYPE} _build_type_upper)

        if(QMSETUP_APPLOCAL_DEPS_PATHS_${_build_type_upper})
            foreach(_item IN LISTS QMSETUP_APPLOCAL_DEPS_PATHS_${_build_type_upper})
                get_filename_component(_item ${_item} ABSOLUTE BASE_DIR ${CMAKE_SOURCE_DIR})
                list(APPEND _searching_paths ${_item})
            endforeach()
        elseif(QMSETUP_APPLOCAL_DEPS_PATHS)
            foreach(_item IN LISTS QMSETUP_APPLOCAL_DEPS_PATHS)
                get_filename_component(_item ${_item} ABSOLUTE BASE_DIR ${CMAKE_SOURCE_DIR})
                list(APPEND _searching_paths ${_item})
            endforeach()
        endif()
    else()
        foreach(_item IN LISTS QMSETUP_APPLOCAL_DEPS_PATHS)
            get_filename_component(_item ${_item} ABSOLUTE BASE_DIR ${CMAKE_SOURCE_DIR})
            list(APPEND _searching_paths ${_item})
        endforeach()
    endif()

    foreach(_item IN LISTS _searching_paths)
        list(APPEND _args -L "${_item}")
    endforeach()

    if(WIN32)
        set(_script powershell.exe -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass
            -File "${QMSETUP_MODULES_DIR}/scripts/windeps.ps1")
    else()
        set(_script bash "${QMSETUP_MODULES_DIR}/scripts/unixdeps.sh")
    endif()

    # Add extra libraries
    #
    # One copy per library rather than per place it was found in. The search
    # paths are in the order they are to be searched, so the first that has it
    # is the one meant, and the rest are shadowed the way a loader would shadow
    # them. The destination is appended while installing, with the library directory.
    set(_copies)

    foreach(_lib IN LISTS FUNC_EXTRA_LIBRARIES)
        foreach(_item IN LISTS _searching_paths)
            set(_path "${_item}/${_lib}")

            if((EXISTS ${_path}) AND(NOT IS_DIRECTORY ${_path}))
                list(APPEND _copies ${_path})
                break()
            endif()
        endforeach()
    endforeach()

    # Add options
    if(FUNC_FORCE)
        list(APPEND _args "-f")
    endif()

    if(FUNC_STANDARD)
        list(APPEND _args "-s")
    endif()

    if(FUNC_VERBOSE)
        list(APPEND _args "-V")
    endif()

    # Windows has no execute permission.
    if(QMSETUP_FORCE_EXECUTABLE_PERMISSIONS AND NOT WIN32)
        list(APPEND _args "-x")
    endif()

    # The expressions reach qmcorecmd through a response file, one argument per
    # line. The command line of the script would require escaping for bash and
    # PowerShell, which interpret characters that regular expressions use. The
    # counter gives each call in a directory a file of its own.
    if(FUNC_EXCLUDE)
        get_property(_count GLOBAL PROPERTY _QM_DEPLOY_DIRECTORY_COUNT)

        if(NOT _count)
            set(_count 0)
        endif()

        math(EXPR _count "${_count} + 1")
        set_property(GLOBAL PROPERTY _QM_DEPLOY_DIRECTORY_COUNT ${_count})

        set(_args_file "${CMAKE_CURRENT_BINARY_DIR}/qm_deploy_directory_${_count}_args.txt")
        set(_args_content)

        foreach(_item IN LISTS FUNC_EXCLUDE)
            string(APPEND _args_content "-e\n${_item}\n")
        endforeach()

        file(WRITE "${_args_file}" "${_args_content}")
        list(APPEND _args --args-file "${_args_file}")
    endif()

    set(_comment_code)

    if(FUNC_COMMENT)
        set(_comment_code "message(STATUS [==[${FUNC_COMMENT}]==])")
    endif()

    # The plugins of the Qt modules that the deployment requires, appended to the command as
    # --plugin, see qm_select_qt_plugins(). The plugins of PLUGINS are left out, being deployed
    # already.
    set(_qt_plugins_code)

    if(FUNC_QT_PLUGINS)
        list(GET _qt_metadata 0 _descriptions)
        list(GET _qt_metadata 1 _qt_plugin_dir)
        list(GET _qt_metadata 2 _suffix)
        list(GET _qt_metadata 3 _prefix)
        list(GET _qt_metadata 4 _qt_bin_dir)
        list(GET _qt_metadata 5 _qt_lib_dir)
        set(_qt_plugins_verbose_code)

        if(FUNC_VERBOSE)
            set(_qt_plugins_verbose_code
                "message(STATUS \"Qt plugins of \${_qt_plugins_MODULES}: \${_qt_plugins}\")")
        endif()

        set(_qt_plugins_code "
        include([==[${QMSETUP_MODULES_DIR}/modules/private/QtPlugins.cmake]==])
        qm_select_qt_plugins(_qt_plugins
            COMMAND \${_command}
            WORKING_DIRECTORY \"\${_install_dir}\"
            CORECMD [==[${QMSETUP_CORECMD_EXECUTABLE}]==]
            SEARCHING_PATHS [==[${_qt_bin_dir};${_qt_lib_dir}]==]
            DESCRIPTIONS [==[${_descriptions}]==]
            PLUGINS_DIR [==[${_qt_plugin_dir}]==]
            SUFFIX [==[${_suffix}]==]
            PREFIX [==[${_prefix}]==]
            EXCLUDE [==[${FUNC_QT_PLUGINS_EXCLUDE};${FUNC_PLUGINS}]==]
            EXCLUDE_MODULES [==[${FUNC_QT_PLUGINS_EXCLUDE_MODULES}]==]
            PLATFORMS [==[${FUNC_QT_PLUGINS_PLATFORMS}]==]
        )
        ${_qt_plugins_verbose_code}

        foreach(_plugin IN LISTS _qt_plugins)
            list(APPEND _command --plugin \${_plugin})
        endforeach()
        ")
    endif()

    # Add install command
    #
    # The command is carried over as a list and rebuilt on the other side, so
    # that a path with a space or a quote in it is one argument there as it is
    # one here. Written by pasting each argument into a string between quotes,
    # anything holding a quote of its own ended the argument early.
    #
    # Bracket arguments, since what goes between them is text and nothing in it
    # is a variable reference or an escape. The list itself is expanded on the
    # way in, being what varies.
    #
    # The directories are resolved here rather than while configuring, against the install prefix
    # that cmake --install --prefix may replace. A relative prefix of --prefix is relative to the
    # current directory, as CMake installs the files, and is made absolute first: the script runs
    # in the install directory, where a relative install directory named a directory inside it.
    install(CODE "
        ${_comment_code}
        get_filename_component(_install_prefix \"\${CMAKE_INSTALL_PREFIX}\" ABSOLUTE)
        get_filename_component(_install_dir [==[${_install_dir}]==] ABSOLUTE
            BASE_DIR \"\${_install_prefix}\")
        get_filename_component(_lib_dir [==[${_lib_dir}]==] ABSOLUTE BASE_DIR \"\${_install_dir}\")
        get_filename_component(_plugin_dir [==[${_plugin_dir}]==] ABSOLUTE
            BASE_DIR \"\${_install_dir}\")
        get_filename_component(_qml_dir [==[${_qml_dir}]==] ABSOLUTE BASE_DIR \"\${_install_dir}\")
        set(_command [==[${_script}]==] -i \"\${_install_dir}\" --plugindir \"\${_plugin_dir}\"
            --libdir \"\${_lib_dir}\" --qmldir \"\${_qml_dir}\")
        list(APPEND _command [==[${_args}]==])

        set(_copies [==[${_copies}]==])

        foreach(_copy IN LISTS _copies)
            list(APPEND _command --copy \"\${_copy}\" \"\${_lib_dir}\")
        endforeach()
        ${_qt_plugins_code}
        execute_process(
            COMMAND \${_command}
            WORKING_DIRECTORY \"\${_install_dir}\"
            COMMAND_ERROR_IS_FATAL ANY
        )
    ")
endfunction()
