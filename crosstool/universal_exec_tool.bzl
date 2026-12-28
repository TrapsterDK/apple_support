"""Rules for creating exec-configured universal tools for repository rules."""

load("//lib:apple_support.bzl", "apple_support")

_APPLE_GENRULE_TOOLCHAIN_TYPE = Label("//rules/private:apple_genrule_toolchain_type")

_HOST_ACTION_ATTRS = apple_support.action_required_attrs() | {
    "_use_auto_exec_groups": attr.bool(default = False),
}

_HOST_ACTION_TOOLCHAINS = [
    config_common.toolchain_type(_APPLE_GENRULE_TOOLCHAIN_TYPE, mandatory = False),
]

def _run_host_action(ctx, *, output, **kwargs):
    """Runs an action that depends only on its inputs and the selected Xcode, so configurations share it."""
    env = {}
    execution_requirements = {"supports-path-mapping": "1"}
    if ctx.toolchains[_APPLE_GENRULE_TOOLCHAIN_TYPE] != None:
        xcode_config = ctx.attr._xcode_config[apple_common.XcodeVersionConfig]
        env = apple_support.apple_host_system_env(xcode_config)
        execution_requirements.update(xcode_config.execution_info())

    ctx.actions.run(
        env = env,
        execution_requirements = execution_requirements,
        outputs = [output],
        **kwargs
    )
    return [DefaultInfo(files = depset([output]))]

def _force_exec_impl(ctx):
    default_into = ctx.attr.target[DefaultInfo]

    return [
        DefaultInfo(
            files = depset(transitive = [default_into.files]),
        ),
    ]

# TODO: Remove once we drop bazel 8.x and the legacy toolchain
force_exec = rule(
    attrs = {
        "target": attr.label(
            cfg = "exec",
            allow_single_file = True,
            mandatory = True,
        ),
    },
    implementation = _force_exec_impl,
    exec_compatible_with = ["@platforms//os:macos"],
)

def _layering_check_modulemap_impl(ctx):
    modulemap = ctx.actions.declare_file("layering_check.modulemap")
    args = ctx.actions.args()
    args.add(modulemap)
    return _run_host_action(
        ctx,
        arguments = [args],
        executable = ctx.executable._generator,
        mnemonic = "LayeringCheckModuleMap",
        output = modulemap,
        progress_message = "Generating %{output}",
        use_default_shell_env = True,
    )

layering_check_modulemap = rule(
    implementation = _layering_check_modulemap_impl,
    attrs = _HOST_ACTION_ATTRS | {
        "_generator": attr.label(
            allow_single_file = True,
            cfg = "exec",
            default = "//crosstool:generate-modulemap.sh",
            executable = True,
        ),
    },
    toolchains = _HOST_ACTION_TOOLCHAINS,
)

def _universal_tool_impl(ctx):
    args = ctx.actions.args()
    args.add_all([
        "--sdk",
        "macosx",
        "clang",
        "-mmacosx-version-min=11.0",
        "-std=c++17",
        "-lc++",
        "-arch",
        "arm64",
        "-arch",
        "x86_64",
        "-O3",
    ])
    args.add("-o", ctx.outputs.out)
    args.add_all(ctx.files.srcs)
    return _run_host_action(
        ctx,
        arguments = [args],
        executable = "/usr/bin/xcrun",
        inputs = ctx.files.srcs + ctx.files.hdrs,
        mnemonic = "UniversalTool",
        output = ctx.outputs.out,
        progress_message = "Compiling %{output}",
    )

_universal_tool = rule(
    implementation = _universal_tool_impl,
    attrs = _HOST_ACTION_ATTRS | {
        "hdrs": attr.label_list(allow_files = True),
        "out": attr.output(mandatory = True),
        "srcs": attr.label_list(allow_files = True),
    },
    toolchains = _HOST_ACTION_TOOLCHAINS,
)

def universal_exec_tool(*, name, out, srcs, hdrs = []):
    _universal_tool(
        name = name + ".target_config",
        srcs = srcs,
        hdrs = hdrs,
        out = out,
    )

    force_exec(
        name = name,
        target = ":{}.target_config".format(name),
    )
