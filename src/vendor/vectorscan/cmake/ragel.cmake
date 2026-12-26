# function for doing all the dirty work in turning a .rl into C++
#
# R package patch: when ragel is not installed, copy the pre-generated
# ${src_file}.rl.cpp that sits next to the .rl instead of running ragel. The
# copy happens at configure time: two targets use each file and nothing orders
# them, so a parallel make would run a build rule for it twice at once. CMake
# reconfigures when the pre-generated source changes. A .rl with none
# (util/ExpressionParser.rl, for upstream's tools only) gets no rule.

function(ragelmaker src_rl)
    get_filename_component(src_dir ${src_rl} PATH) # old cmake needs PATH
    get_filename_component(src_file ${src_rl} NAME_WE)
    set(rl_out ${CMAKE_CURRENT_BINARY_DIR}/${src_dir}/${src_file}.cpp)
    set(rl_pregen ${CMAKE_CURRENT_SOURCE_DIR}/${src_dir}/${src_file}.rl.cpp)
    if (RAGEL)
        add_custom_command(
            OUTPUT ${CMAKE_CURRENT_BINARY_DIR}/${src_dir}/${src_file}.cpp
            COMMAND ${CMAKE_COMMAND} -E make_directory ${CMAKE_CURRENT_BINARY_DIR}/${src_dir}
            COMMAND ${RAGEL} ${CMAKE_CURRENT_SOURCE_DIR}/${src_rl} -o ${rl_out} -G0
            DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/${src_rl}
            )
    elseif (EXISTS ${rl_pregen})
        configure_file(${rl_pregen} ${rl_out} COPYONLY)
    endif ()
    add_custom_target(ragel_${src_file} DEPENDS ${rl_out})
    set_source_files_properties(${rl_out} PROPERTIES GENERATED TRUE)
endfunction(ragelmaker)
