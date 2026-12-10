import XCLIUtils
import XPIF
import Foundation
import XUtils
import Dependencies

struct SwiftPMBuildDescriber {
    let project: XToolProject.SwiftPM

    var schema: PackSchema { project.base.schema }

    static let supportedPlatforms = ["macosx", "iphoneos", "iphonesimulator"]

    init(project: XToolProject.SwiftPM) {
        self.project = project
    }

    func describe() async throws -> XPIF.Container {
        try await describe(basePIF: basePIF())
    }

    func basePIF() async throws -> XPIF.Container {
        try await d.swiftPMPIFDumper.dump(packagePath: project.manifest.deletingLastPathComponent())
    }

    /// Generated dynamic variants remain in the graph, but are not separate manifest products.
    static func products(in project: XPIF.Project) -> [XPIF.Target] {
        let targets = project.targets.compactMap { base -> XPIF.Target? in
            guard case .target(let target) = base else { return nil }
            return target
        }
        let variants = Set(targets.compactMap(\.dynamicTargetVariantId))
        return targets.filter { $0.id.value.hasPrefix("PACKAGE-PRODUCT:") && !variants.contains($0.id) }
    }

    func describe(basePIF pif: XPIF.Container) throws -> XPIF.Container {
        var container = pif
        #if !os(macOS)
        container.workspace.projects = container.workspace.projects.map { $0.withoutRelocatableLinkage() }
        #endif
        let mainProjectIndex = try container.workspace.projects.firstIndex {
            $0.projectDir == container.workspace.path && $0.id != "AGGREGATE"
        }.orThrow(Console.Error("Could not find main target"))
        var project = container.workspace.projects[mainProjectIndex]
        let products = try bundleProducts(in: project)
        let root = URL(filePath: container.workspace.path, directoryHint: .isDirectory)
        // we don't use TemporaryDirectory: we need stable paths to avoid the PIF changing, but
        // TemporaryDirectory includes a random UUID in the path
        // Stable paths also keep Swift Build's incremental state reusable.
        let temporaryDirectory = root.appending(path: "xtool/.xtool-tmp")
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
        let source = temporaryDirectory.appending(path: "empty.c")
        try writeIfChanged(Data(), to: source)

        for product in products {
            if product.packageProduct.productType == .staticArchive {
                var packageProduct = product.packageProduct
                // Let SwiftBuild expand the app or extension product's libraries into the final link. A static
                // archive cannot carry its dynamic dependencies into the app or extension's linker command.
                packageProduct.productType = .packageProduct
                project[target: .init(rawValue: packageProduct.id)] = packageProduct
            }
            let target = try bundleTarget(
                product, extensions: product.isEmbedded ? [] : Array(products.dropFirst()),
                root: root, source: source, project: &project
            )
            try project.addTarget { _ in target }
        }
        container.workspace.projects[mainProjectIndex] = project
        try container.workspace.addUmbrellaTarget(toProjectAt: mainProjectIndex)
        return container
    }

    private func bundleTarget(
        _ product: ProjectProduct,
        extensions: [ProjectProduct],
        root: URL,
        source: URL,
        project: inout XPIF.Project
    ) throws -> XPIF.Target {
        let id = product.targetGUID
        let settings = try bundleSettings(product, root: root)
        let sourceReference = project.mainGroup.addFileReference { _ in
            XPIF.FileReference(id: "\(id):source-ref", path: source.path, pathBase: .absolute)
        }
        var phases: [XPIF.BuildPhase] = [
            .sources(.init(id: "\(id):sources", files: [
                .init(id: "\(id):source", fileRef: sourceReference),
            ])),
            .frameworks(.init(id: "\(id):frameworks", files: [
                .init(id: "\(id):product", ref: .targetProduct(id: product.packageProduct.id)),
            ])),
        ]
        let (compiled, resources) = resourceBuildFiles(product, root: root, project: &project)
        if !compiled.isEmpty {
            // Asset catalogs, Interface Builder files and string catalogs are compiled (actool, ibtool,
            // xcstringstool) into the bundle, as in an Xcode target; copied verbatim, iOS can't read them.
            phases.append(.copyBundleResources(.init(id: "\(id):compiled-resources", files: compiled)))
        }
        if !resources.isEmpty {
            // Copy verbatim, including directory resources, just as the original packer did.
            phases.append(.copyFiles(.init(
                common: .init(id: "\(id):resources", files: resources),
                destinationSubfolder: .resources
            )))
        }
        let foundationExtensions = extensions.filter { $0.isExtension && !$0.isExtensionKit }
        let extensionKitExtensions = extensions.filter(\.isExtensionKit)
        let appClips = extensions.filter(\.isAppClip)
        for (group, suffix, destination, subpath) in [
            (foundationExtensions, "extensions", XPIF.CopyFilesBuildPhase.DestinationSubfolder.plugins, ""),
            (extensionKitExtensions, "extensionkit-extensions", .buildSetting("$(EXTENSIONS_FOLDER_PATH)"), ""),
            (appClips, "app-clips", .wrapper, "AppClips"),
        ] where !group.isEmpty {
            var phase = XPIF.CopyFilesBuildPhase(
                common: .init(id: "\(id):\(suffix)", files: group.map { ext in
                    .init(id: "\(id):embed:\(ext.product)", ref: .targetProduct(id: ext.targetGUID),
                          removeHeadersOnCopy: true)
                }),
                destinationSubfolder: destination
            )
            phase.destinationSubpath = subpath
            phases.append(.copyFiles(phase))
        }
        return XPIF.Target(
            id: id,
            productType: product.isExtensionKit ? .extensionKitExtension
                : product.isExtension ? .appExtension
                : product.isAppClip ? .appClip : .application,
            name: product.targetName,
            productName: "\(product.product).\(product.isExtension ? "appex" : "app")",
            approvedByUser: true,
            buildConfigs: ["Debug", "Release"].map { configuration in
                .init(id: "\(id):\(configuration)", name: configuration, settings: settings)
            },
            buildPhases: phases,
            dependencies: [.init(targetId: product.packageProduct.id)]
                + extensions.map { .init(targetId: $0.targetGUID) }
        )
    }

    private func bundleSettings(_ product: ProjectProduct, root: URL) throws -> XPIF.BuildSettings {
        let (plist, plistSettings) = try product.infoPlistConfiguration(at: root)
        var settings = plistSettings
        if !plist.isEmpty {
            let directory = root.appending(path: "xtool/.xtool-tmp/\(product.targetName)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let infoPath = directory.appending(path: "Info.plist")
            try writeIfChanged(PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0), to: infoPath)
            settings[.INFOPLIST_FILE] = infoPath.path
        }
        // Swift Build specializes the app or extension for the build request's run destination.
        // Deployment targets are inherited from SwiftPM's project configurations.
        settings[.SDKROOT] = "auto"
        settings[.SDK_VARIANT] = "auto"
        settings[.SUPPORTED_PLATFORMS] = Self.supportedPlatforms
        if let entitlementsPath = product.entitlementsPath {
            settings[single: "CODE_SIGN_ENTITLEMENTS"] = URL(fileURLWithPath: entitlementsPath, relativeTo: root)
                .standardizedFileURL.path
        }
        settings[.SKIP_INSTALL] = product.isEmbedded ? "YES" : "NO"
        settings[.INSTALL_PATH] = "/"
        settings[.LD_RUNPATH_SEARCH_PATHS, .iOS] = ["$(inherited)", "@executable_path/Frameworks"]
        settings[.LD_RUNPATH_SEARCH_PATHS, .macOS] = ["$(inherited)", "@executable_path/../Frameworks"]
        if product.isExtension {
            settings[.APPLICATION_EXTENSION_API_ONLY] = "YES"
            // SwiftPM selects swiftc as the linker driver, but Swift Build's extension
            // product type passes -fapplication-extension, which requires clang.
            settings[single: "LINKER_DRIVER"] = "clang"
            if product.isExtensionKit {
                // Its Info.plist already declares EXAppExtensionAttributes (that's how it was
                // recognized), so don't derive them from code with exutil, which xtool's SDK lacks.
                settings[single: "EX_DISABLE_APPEXTENSION_ATTRIBUTES_GENERATION"] = "YES"
            }
            settings[.LD_RUNPATH_SEARCH_PATHS, .iOS] = [
                "$(inherited)", "@executable_path/Frameworks", "@executable_path/../../Frameworks",
            ]
            settings[.LD_RUNPATH_SEARCH_PATHS, .macOS] = [
                "$(inherited)", "@executable_path/../Frameworks", "@executable_path/../../../../Frameworks",
            ]
        }
        return settings
    }

    /// Resources Swift Build compiles into the bundle, by file extension.
    private static let compiledResourceExtensions: Set<String> = ["xcassets", "storyboard", "xib", "xcstrings"]

    /// The resources of `product`: those to compile, and those to copy verbatim.
    private func resourceBuildFiles(
        _ product: ProjectProduct, root: URL, project: inout XPIF.Project
    ) -> (compiled: [XPIF.BuildFile], verbatim: [XPIF.BuildFile]) {
        var visited: Set<String> = []
        var compiled: [XPIF.BuildFile] = []
        var verbatim: [XPIF.BuildFile] = []
        let paths = product.resources + (product.iconPath.map { [$0] } ?? [])
        for (index, path) in paths.enumerated() {
            let url = URL(fileURLWithPath: path, relativeTo: root).standardizedFileURL
            guard visited.insert(url.path).inserted else { continue }
            let compile = Self.compiledResourceExtensions.contains(url.pathExtension.lowercased())
            var isDirectory: ObjCBool = false
            _ = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            let id: XPIF.GUID = "\(product.targetGUID):resource:\(index)"
            let reference = project.mainGroup.addFileReference { _ in
                // A folder file type would make an asset catalog a folder reference, copied as is;
                // without one Swift Build types it by extension.
                XPIF.FileReference(id: "\(id):ref", path: url.path, pathBase: .absolute,
                                   fileType: isDirectory.boolValue && !compile ? "folder" : nil)
            }
            if compile {
                compiled.append(.init(id: id, fileRef: reference))
            } else {
                verbatim.append(.init(id: id, fileRef: reference))
            }
        }
        return (compiled, verbatim)
    }

    private func writeIfChanged(_ data: Data, to url: URL) throws {
        guard (try? Data(contentsOf: url)) != data else { return }
        try data.write(to: url)
    }
}

private extension ProjectProduct {
    var targetGUID: XPIF.GUID {
        isExtension ? "xtool:extension:\(product)" : isAppClip ? "xtool:app-clip:\(product)" : "xtool:main-app"
    }
}

extension XPIF.Project {
    func withoutRelocatableLinkage() -> XPIF.Project {
        var project: XPIF.Project = self
        project.targets = project.targets.map { base in
            guard case var .target(target) = base else { return base }
            if target.productType == .commonStaticArchive {
                // `commonStaticArchive` combines individual `.o` files into one mega `.o` for
                // the entire module, using `<linker> -r`.
                //
                // Unfortunately, lld (which we use on Linux) doesn't yet support `-r` for Darwin
                // targets. So use the `objectLibrary` product type instead, which keeps around
                // loose `.o` files for each source file, instead of trying to merge them.
                target.productType = .objectLibrary
                // FIXME: objlib breaks lipo for fat binaries targetting macOS
            }
            return .target(target)
        }
        return project
    }
}
