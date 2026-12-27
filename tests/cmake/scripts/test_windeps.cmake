# The Windows deployment helper, which gathers the binaries and the arguments that converge on
# qmcorecmd. It is a script rather than a CMake module, so the checks invoke it as a process.
#
# The input tree is deliberately larger than cmd.exe can hold in one variable: its former batch
# implementation accumulated every full path in FILES, silently lost the tail after 8191
# characters, and left the dependencies of those binaries behind. More than eighty binaries with
# long names keep that condition present here. qmcorecmd -V reports every root it resolves, which
# says whether the entire input tree reached it.

include(${QMTEST_HARNESS})

if(NOT WIN32)
    message(FATAL_ERROR "test_windeps is registered only on Windows")
endif()

get_filename_component(_project_root "${QMSETUP_API}/../.." ABSOLUTE)
set(_script "${_project_root}/cmake/scripts/windeps.ps1")
set(_input "${QMTEST_WORK_DIR}/input tree with spaces")
set(_plugin_dir "${QMTEST_WORK_DIR}/plugins")
set(_library_dir "${QMTEST_WORK_DIR}/libraries")
set(_qml_dir "${QMTEST_WORK_DIR}/qml")

file(MAKE_DIRECTORY "${_input}/deeply/nested/directory")
string(REPEAT "a" 72 _padding)

set(_inputs)
foreach(_index RANGE 0 83)
    set(_name "qmtest_windeps_input_${_index}_${_padding}.dll")
    if(_index LESS 42)
        set(_path "${_input}/${_name}")
    else()
        set(_path "${_input}/deeply/nested/directory/${_name}")
    endif()

    file(CREATE_LINK "${QMCORECMD}" "${_path}" COPY_ON_ERROR)
    list(APPEND _inputs "${_path}")
endforeach()

set(_total 0)
foreach(_path IN LISTS _inputs)
    string(LENGTH "${_path}" _length)
    math(EXPR _total "${_total} + ${_length} + 1")
endforeach()

set(_exceeds_cmd_limit)
if(_total GREATER 8191)
    set(_exceeds_cmd_limit on)
endif()
qmtest_true("the input paths exceed the cmd.exe variable limit" "${_exceeds_cmd_limit}")

# A bare -m used to find the executable in the working directory. Give it a
# distinct name so an installed qmcorecmd on PATH cannot satisfy the check.
file(CREATE_LINK "${QMCORECMD}" "${QMTEST_WORK_DIR}/qmtest_local.exe" COPY_ON_ERROR)

file(MAKE_DIRECTORY "${QMTEST_WORK_DIR}/extra/icons")
foreach(_name IN ITEMS icon1 icon2 icon2d other)
    file(CREATE_LINK "${QMCORECMD}" "${QMTEST_WORK_DIR}/extra/icons/${_name}.dll" COPY_ON_ERROR)
endforeach()

function(qmtest_windeps_run _host _prefix)
    execute_process(
        COMMAND "${_host}" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass
            -File "${_script}" -i "${_input}" -m qmtest_local.exe
            --extra "${QMTEST_WORK_DIR}/extra" --plugin "icons/icon*"
            --plugindir "${_plugin_dir}" --libdir "${_library_dir}" --qmldir "${_qml_dir}" -V
        WORKING_DIRECTORY "${QMTEST_WORK_DIR}"
        RESULT_VARIABLE _result
        OUTPUT_VARIABLE _stdout
        ERROR_VARIABLE _stderr
    )

    set("${_prefix}_result" "${_result}" PARENT_SCOPE)
    set("${_prefix}_output" "${_stdout}\n${_stderr}" PARENT_SCOPE)
endfunction()

function(qmtest_windeps_check _host _label)
    set(_plugin_dir "${_plugin_dir}/${_label}")
    qmtest_windeps_run("${_host}" _run)
    qmtest_equal("${_label} exits successfully" "${_run_result}" "0")

    string(TOLOWER "${_run_output}" _output)
    set(_missing)

    foreach(_path IN LISTS _inputs)
        file(TO_NATIVE_PATH "${_path}" _native_path)
        string(TOLOWER "${_native_path}" _native_path)
        string(FIND "${_output}" "resolve: \"${_native_path}\"" _position)

        if(_position EQUAL -1)
            list(APPEND _missing "${_native_path}")
        endif()
    endforeach()

    list(LENGTH _missing _missing_count)
    qmtest_equal("${_label} gives every input binary to qmcorecmd" "${_missing_count}" "0")
    file(GLOB _plugins RELATIVE "${_plugin_dir}/icons" "${_plugin_dir}/icons/*.dll")
    qmtest_equal("${_label} deploys only the matching release plugins" "${_plugins}" "icon1.dll;icon2.dll")
    qmtest_not_exists("${_label} removes its response file" "${QMTEST_WORK_DIR}/windeps_args.txt")
endfunction()

find_program(_windows_powershell NAMES powershell.exe powershell)
qmtest_true("Windows PowerShell is available" "${_windows_powershell}")
if(_windows_powershell)
    qmtest_windeps_check("${_windows_powershell}" "Windows PowerShell")
endif()

# Deploy.cmake always invokes the system powershell.exe. The script itself also runs under
# PowerShell 7, checked here where that host is installed.
find_program(_pwsh NAMES pwsh.exe pwsh)
if(_pwsh)
    qmtest_windeps_check("${_pwsh}" "PowerShell 7")
else()
    message(STATUS "Skipped PowerShell 7: pwsh is not installed")
endif()

qmtest_report()
