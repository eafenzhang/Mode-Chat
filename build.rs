fn main() {
    println!("cargo:rerun-if-changed=assets/app.rc");
    println!("cargo:rerun-if-changed=assets/app.manifest");
    println!("cargo:rerun-if-changed=assets/icons/app.ico");
    #[cfg(windows)]
    {
        // 应用图标（资源管理器/快捷方式/安装器会显示）。
        //
        // 只放图标 —— 清单不在这里编。原因见仓库根 `xtask-embed-manifest.ps1`
        // 与 README「构建」一节：本工程用 `mt.exe` 在链接之后补清单。
        let _ = embed_resource::compile("assets/app.rc", embed_resource::NONE);
    }
}
