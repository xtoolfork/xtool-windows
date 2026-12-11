# Makes CocoaPods run on Windows. Load it before CocoaPods, e.g.
#   set RUBYOPT=-rC:/path/to/xtool/Windows/cocoapods/xtool_cocoapods_windows.rb
# (Windows/cocoapods/pod.cmd does this for you).

if Gem.win_platform?
  # CocoaPods downloads pods through Ethon, which loads libcurl through FFI; RubyInstaller's
  # MSYS2 has it (pacman -S mingw-w64-ucrt-x86_64-curl), but not on the DLL search path.
  msys_bin = File.join(RbConfig::CONFIG['prefix'], 'msys64', 'ucrt64', 'bin')
  if File.exist?(File.join(msys_bin, 'libcurl-4.dll'))
    begin
      require 'ruby_installer/runtime'
      RubyInstaller::Runtime.add_dll_directory(msys_bin)
    rescue LoadError, StandardError
      ENV['PATH'] = "#{msys_bin};#{ENV['PATH']}"
    end
  end

  # Pod prepare scripts (React Native's glog `configure`) ask `xcrun` for an iOS compiler:
  # bin/ has an xcrun and a compiler wrapper backed by xtool's Darwin SDK.
  ENV['PATH'] = "#{File.join(__dir__, 'bin')};#{ENV['PATH']}"

  module XToolCocoaPodsWindows
    # A per-user directory with a copy of Windows' tar.exe (System32 files can't be hard-linked
    # without owning them), refreshed when Windows updates it. nil without one.
    def self.windows_tar_dir
      system_tar = File.join(ENV.fetch('SystemRoot', 'C:/Windows'), 'System32', 'tar.exe')
      base = ENV['LOCALAPPDATA']
      return nil unless base && File.exist?(system_tar)
      dir = File.join(base, 'xtool', 'windows-tar')
      copy = File.join(dir, 'tar.exe')
      unless File.exist?(copy) && File.size(copy) == File.size(system_tar) && File.mtime(copy) >= File.mtime(system_tar)
        FileUtils.mkdir_p(dir)
        FileUtils.cp(system_tar, copy)
      end
      dir
    rescue SystemCallError
      nil
    end

    # The first `dir/relative` that exists, walking up from `dir`.
    def self.find_up(dir, relative)
      loop do
        candidate = File.join(dir, relative)
        return candidate if File.exist?(candidate)
        parent = File.dirname(dir)
        return nil if parent == dir
        dir = parent
      end
    end

    # Windows cannot delete a file while it is open, and CocoaPods deletes its cache lock
    # files while still holding them. Release the handle first.
    module CacheLock
      def lock(location, lock_type)
        raise ArgumentError, 'no block given' unless block_given?
        lockfile = "#{location}.lock"
        f = File.open(lockfile, File::CREAT, 0o644)
        f.flock(lock_type)
        begin
          yield location
        ensure
          f.flock(File::LOCK_UN)
          f.close
          begin
            File.delete(lockfile)
          rescue Errno::EACCES, Errno::ENOENT
            # Another process holds it; it deletes the file when it is done.
          end
        end
      end
    end

    # CocoaPods mirrors a cached pod into Pods/ with `rsync -a --exclude=.git --delete`;
    # Windows has no rsync.
    module CacheCopy
      def rsync_contents(source, destination)
        require 'fileutils'
        FileUtils.rm_rf(destination)
        FileUtils.mkdir_p(destination)
        Dir.each_child(source) do |child|
          next if child == '.git'
          FileUtils.cp_r(File.join(source, child), destination, preserve: true)
        end
      end
    end

    # The embed frameworks script runs `/usr/bin/codesign`; in Git for Windows' sh, /usr/bin is
    # Git's. xtool puts its codesign (and rsync) on the scripts' PATH, so call it by name.
    # Git for Windows also has no `rev`, which the scripts use to take what follows the last `:`
    # of `lipo -info`; awk does the same.
    module ScriptTools
      def generate
        super
          .gsub('/usr/bin/codesign ', 'codesign ')
          .gsub(%q{| rev | cut -d ':' -f1 | awk '{$1=$1;print}' | rev}, %q{| awk -F: '{print $NF}' | awk '{$1=$1;print}'})
          # resources under $PODS_CONFIGURATION_BUILD_DIR are C:\... paths: absolute, not under $PODS_ROOT
          .gsub('if [[ "$1" = /* ]] ; then', 'if [[ "$1" = /* || "$1" =~ ^[A-Za-z]: ]] ; then')
      end
    end

    # Podfiles (React Native's) check `xcodebuild -version`; there is no xcodebuild on Windows.
    # Answer from the Xcode in xtool's Darwin SDK: Xcode N.x ships the iOS N.x platform, and the
    # slim SDK keeps the platform's Info.plist (not Xcode's own).
    module XcodebuildVersion
      def self.text
        @text ||= begin
          sdk = ENV['XTL_SDK_PATH'] || File.join(Dir.home, '.config', 'xtool', 'darwin.xtoolsdk')
          plist = File.join(sdk, 'Xcode.app', 'Contents', 'Developer', 'Platforms',
                            'iPhoneOS.platform', 'Info.plist')
          require 'cfpropertylist'
          info = CFPropertyList.native_types(CFPropertyList::List.new(file: plist).value)
          "Xcode #{info.fetch('Version')}\nBuild version xtool\n"
        end
      end
    end

    module Backticks
      # React Native writes ios/.xcode.env(.local) with `system("echo 'export ...' > FILE")`; cmd.exe
      # keeps the quotes and adds CRLF, so build scripts that source the file fail. Write it here.
      # The .local file (per machine, not committed) also puts this directory's bin/ on PATH, for
      # the macOS commands React Native's build scripts call (`ipconfig getifaddr`).
      def system(*args)
        if args.length == 1 && args.first.is_a?(String) &&
           (m = args.first.strip.match(/\Aecho '([^']*)' > (\S+)\z/))
          content = "#{m[1]}\n"
          if m[2].end_with?('.xcode.env.local')
            to_posix = ->(path) { path.tr('\\', '/').sub(/\A([A-Za-z]):/) { "/#{$1.downcase}" } }
            dirs = [to_posix.(File.join(__dir__, 'bin'))]
            # Node scripts in build phases (React Native's replace-rncore-version.js) spawn `tar`,
            # which finds Git's MSYS tar first: it reads `C:\...` as a remote host and can't create
            # symlinks. A directory holding only Windows' tar (bsdtar) goes first. Not all of
            # System32: its `find` and `sort` would shadow the POSIX ones.
            if (tar_dir = XToolCocoaPodsWindows.windows_tar_dir)
              dirs.unshift(to_posix.(tar_dir))
            end
            content += "export PATH=\"#{dirs.join(':')}:$PATH\"\n"
            # react-native-xcode.sh hands bundle.js `--config-cmd "'$NODE_BINARY' '.../cli.js' config"`,
            # which Node's execSync runs through cmd.exe, where single quotes don't quote.
            node = `where node 2>NUL`.lines.first.to_s.strip
            cli = XToolCocoaPodsWindows.find_up(File.dirname(File.expand_path(m[2])),
                                                'node_modules/react-native/cli.js')
            if !node.empty? && cli
              content += "export CONFIG_CMD='\"#{node}\" \"#{cli.tr('/', '\\')}\" config'\n"
            end
          end
          File.binwrite(m[2], content)
          return true
        end
        super
      end

      def `(command)
        return XcodebuildVersion.text if command.strip == 'xcodebuild -version'
        # `command -v TOOL` is a POSIX shell builtin (React Native looks for ccache with it);
        # `where` is Windows' equivalent: a path and success, or nothing and failure.
        if (tool = command.strip[/\Acommand -v (\S+)\z/, 1])
          return super("where #{tool} 2>NUL").lines.first.to_s
        end
        # Backticks run through cmd.exe, which keeps single quotes and has no /dev/null: React
        # Native's Hermes check `curl -o /dev/null -Iw '%{http_code}' ...` would get "'200'"
        # and build Hermes from source instead of downloading the release.
        if command.start_with?('curl ')
          command = command.gsub('/dev/null', 'NUL').gsub(/'([^'"]*)'/, '"\1"')
        end
        super(command)
      end
    end
  end

  module XToolCocoaPodsWindows
    # Ruby's Dir.glob fails with ENAMETOOLONG past 260 characters on Windows, even with long
    # paths enabled, and pods such as React Native's ReactNativeDependencies nest deeper than
    # that. Find walks directories with the long-path-aware calls; same result as the glob.
    module LongPathList
      def read_file_system
        unless root.exist?
          raise Pod::Informative, "Attempt to read non existent folder `#{root}`."
        end
        require 'find'
        dirs = []
        files = []
        root_path = root.cleanpath.to_s
        root_length = root_path.length + File::SEPARATOR.length
        Find.find(root_path) do |f|
          next if f == root_path
          (File.directory?(f) ? dirs : files) << f.slice(root_length, f.length - root_length)
        end
        dirs.sort_by!(&:upcase)
        files.sort_by!(&:upcase)
        @dirs = dirs
        @files = files
        @glob_cache = {}
      end
    end

    # The same for Dir.glob anywhere else (the pod cleaner, Pathname.glob): when it fails on a
    # long path, walk the pattern's fixed leading directory with Find and match the rest.
    module LongPathGlob
      WILDCARD = /[*?\[{]/

      def glob(pattern, flags = 0, **options, &block)
        super
      rescue Errno::ENAMETOOLONG
        pattern = pattern.to_path if pattern.respond_to?(:to_path) # Pathname.glob passes a Pathname
        raise unless pattern.is_a?(String) && (options.keys - %i[base sort]).empty?
        base = options[:base]
        if base.nil? || base.to_s.empty?
          matches = XToolCocoaPodsWindows::LongPathGlob.find_glob(pattern, flags)
        else
          prefix = "#{base.to_s.chomp('/')}/"
          matches = XToolCocoaPodsWindows::LongPathGlob.find_glob(prefix + pattern, flags)
            .map { |path| path.delete_prefix(prefix) }
        end
        block ? matches.each(&block) && nil : matches
      end

      def self.find_glob(pattern, flags)
        require 'find'
        components = pattern.split('/')
        fixed = components.take_while { |c| c !~ WILDCARD }
        raise Errno::ENAMETOOLONG, pattern if fixed.length == components.length
        base = fixed.join('/')
        base = '.' if base.empty?
        rest = components.drop(fixed.length).join('/')
        match_flags = flags | File::FNM_PATHNAME | File::FNM_EXTGLOB
        results = []
        Find.find(base) do |path|
          next if path == base
          relative = path.delete_prefix("#{base}/")
          results << (fixed.empty? ? relative : path) if File.fnmatch?(rest, relative, match_flags)
        end
        results.sort
      end
    end

    # CocoaPods links headers into Pods/Headers with hard links on Windows. clang on Windows doesn't
    # see a hard link as the same file as its source, so a header reached both ways (React Native's
    # SocketRocket: "SRSecurityPolicy.h" and <SocketRocket/SRSecurityPolicy.h>) is #imported twice:
    # "duplicate interface definition". Symbolic links, as on macOS, are one file to clang; they
    # need Developer Mode (or admin), so fall back to the hard link without it.
    module HeaderSymlinks
      def add_file(namespace, relative_header_path, mkdir: true)
        namespaced_path = root + namespace
        namespaced_path.mkpath if mkdir
        absolute_source = sandbox.root + relative_header_path
        target = namespaced_path + relative_header_path.basename
        begin
          FileUtils.rm_f(target)
          File.symlink(absolute_source.relative_path_from(namespaced_path).to_s, target.to_s)
        rescue NotImplementedError, SystemCallError
          unless @xtool_warned_symlinks
            Pod::UI.warn 'Symbolic links are unavailable (turn on Developer Mode); headers are hard ' \
                         'links, which clang may #import twice.'
            @xtool_warned_symlinks = true
          end
          FileUtils.ln(absolute_source, namespaced_path, force: true)
        end
        target
      end
    end

    # Pathname#relative_path_from on Windows treats a backslash as part of a name, so
    # C:\app\node_modules from C:\app\ios gives "..\node_modules" glued into one component, and
    # React Native splices that into shell scripts, where sh eats the backslashes. Compute it on
    # forward-slash paths.
    module SlashRelativePath
      def relative_path_from(base)
        base_s = base.to_s
        return super unless to_s.include?('\\') || base_s.include?('\\')
        Pathname.new(to_s.tr('\\', '/')).relative_path_from(Pathname.new(base_s.tr('\\', '/')))
      end
    end

    # React Native's hermes-engine points HERMES_CLI_PATH at the hermes-compiler package's macOS
    # hermesc (osx-bin/hermesc); the same package ships win64-bin/hermesc.exe.
    module WindowsHermesc
      def user_target_xcconfig
        super.transform_values do |value|
          next value unless value.is_a?(String) && value.end_with?('hermesc/osx-bin/hermesc')
          value.sub(%r{hermesc/osx-bin/hermesc\z}, 'hermesc/win64-bin/hermesc.exe')
        end
      end
    end

    # Pods downloaded as tarballs (React Native's hermes-engine) contain framework symlinks that
    # point at files later in the archive; Git's MSYS tar can't create those. Windows' own tar
    # (bsdtar) creates real symlinks.
    module WindowsTar
      WINDOWS_TAR = File.join(ENV.fetch('SystemRoot', 'C:/Windows'), 'System32', 'tar.exe')

      def tar!(*command)
        return super unless File.exist?(WINDOWS_TAR)
        require 'open3'
        output, status = Open3.capture2e(WINDOWS_TAR, *command.flatten.map(&:to_s))
        raise Pod::Downloader::DownloaderError, "#{WINDOWS_TAR} #{command.join(' ')}\n\n#{output}" unless status.success?
        output
      end
    end

    # Podspecs (React Native's) take paths from `node -p "require.resolve(...)"`, which prints
    # `C:\...`, and later splice them into JavaScript strings, where `\U` is an invalid escape.
    # Hand them `C:/...` instead; Ruby and Node read both.
    module NodePaths
      NODE_PRELOAD = File.join(__dir__, 'node-posix-relative.js').tr('\\', '/')

      def execute_command(executable, command, raise_on_failure = true)
        if executable == 'node'
          saved = ENV['NODE_OPTIONS']
          ENV['NODE_OPTIONS'] = [saved, "--require=#{NODE_PRELOAD}"].compact.join(' ')
          begin
            output = super
          ensure
            ENV['NODE_OPTIONS'] = saved
          end
        else
          output = super
        end
        if executable == 'node' && command.first == '-p' && output.strip.match?(/\A[A-Za-z]:\\/)
          output = output.tr('\\', '/')
        end
        output
      end
    end
  end

  # Ruby's opendir fails past 260 characters (ENAMETOOLONG) even with long paths enabled, while
  # files and mkdir work: FileUtils.cp_r/rm_rf, Find and Dir.glob then stop inside React Native's
  # ReactNativeDependencies.xcframework (in the pod cache, the sandbox and the cleaner).
  # FindFirstFileW with a \\?\ path has no such limit; it lists what opendir can't.
  module XToolCocoaPodsWindows
    module LongDirListing
      require 'fiddle'
      require 'fiddle/import'
      extend Fiddle::Importer
      dlload 'kernel32.dll'
      extern 'void* FindFirstFileW(void*, void*)'
      extern 'int FindNextFileW(void*, void*)'
      extern 'int FindClose(void*)'

      FIND_DATA_SIZE = 592 # WIN32_FIND_DATAW
      NAME_OFFSET = 44     # cFileName
      INVALID_HANDLE = (1 << (8 * Fiddle::SIZEOF_VOIDP)) - 1
      UTF16_NUL = "\0".encode('UTF-16LE')

      def self.children(path)
        full = File.expand_path(path.to_s).tr('/', '\\')
        prefixed = full.start_with?('\\\\') ? "\\\\?\\UNC\\#{full[2..]}" : "\\\\?\\#{full}"
        pattern = "#{prefixed}\\*".encode('UTF-16LE') + UTF16_NUL
        data = Fiddle::Pointer.malloc(FIND_DATA_SIZE, Fiddle::RUBY_FREE)
        handle = FindFirstFileW(Fiddle::Pointer[pattern], data)
        raise Errno::ENOENT, path.to_s if handle.to_i == INVALID_HANDLE
        names = []
        begin
          loop do
            name = data[NAME_OFFSET, 520].force_encoding('UTF-16LE')
            name = name[0, name.index(UTF16_NUL) || name.length].encode('UTF-8')
            names << name unless name == '.' || name == '..'
            break if FindNextFileW(handle, data).zero?
          end
        ensure
          FindClose(handle)
        end
        names
      end

      def children(path, **opts)
        super
      rescue Errno::ENAMETOOLONG
        XToolCocoaPodsWindows::LongDirListing.children(path)
      end

      def entries(path, **opts)
        super
      rescue Errno::ENAMETOOLONG
        ['.', '..'] + XToolCocoaPodsWindows::LongDirListing.children(path)
      end

      def each_child(path, **opts, &block)
        return enum_for(:each_child, path, **opts) unless block
        Dir.children(path, **opts).each(&block)
        nil
      end
    end
  end
  Dir.singleton_class.prepend(XToolCocoaPodsWindows::LongDirListing)

  module XToolCocoaPodsWindows
    # React Native's prebuilt core switches Debug/Release in a build phase by deleting
    # React.xcframework and extracting the other tarball. Interrupted there (Ctrl+C), the
    # framework is gone while the marker may already name the configuration, so builds don't
    # bring it back, and pod install, finding no framework, drops its search paths: every
    # <React/...> import then fails. Put the Debug framework back from the tarball in Pods first.
    module RestorePrebuiltReact
      def install!
        XToolCocoaPodsWindows::RestorePrebuiltReact.restore(sandbox.root.to_s)
        super
      end

      def self.restore(pods)
        dir = File.join(pods, 'React-Core-prebuilt')
        return if !File.directory?(dir) || File.exist?(File.join(dir, 'React.xcframework'))
        tarball = Dir.glob(File.join(pods, 'ReactNativeCore-artifacts', 'reactnative-core-*-debug.tar.gz')).first
        script = XToolCocoaPodsWindows.find_up(pods, 'node_modules/react-native/scripts/replace-rncore-version.js')
        return unless tarball && script
        version = File.basename(tarball)[/reactnative-core-(.+)-debug\.tar\.gz/, 1]
        Pod::UI.warn 'React.xcframework is missing (an interrupted Debug/Release switch); restoring it.'
        File.write(File.join(dir, '.last_build_configuration'), 'Release')
        # Windows' tar first: Git's reads C:\... as a remote host
        path = [XToolCocoaPodsWindows.windows_tar_dir&.tr('/', '\\'), ENV['PATH']].compact.join(File::PATH_SEPARATOR)
        Dir.chdir(pods) do
          system({ 'PATH' => path }, 'node', script, '-c', 'Debug', '-r', version, '-p', pods)
        end
      end
    end
  end

  # Ruby 3 carries a prepend into Kernel through to every object that already includes it.
  Kernel.prepend(XToolCocoaPodsWindows::Backticks)

  require 'cocoapods'
  Pod::Executable.singleton_class.prepend(XToolCocoaPodsWindows::NodePaths)
  Pod::Sandbox::PathList.prepend(XToolCocoaPodsWindows::LongPathList)
  Pod::Installer.prepend(XToolCocoaPodsWindows::RestorePrebuiltReact)
  Pod::Sandbox::HeadersStore.prepend(XToolCocoaPodsWindows::HeaderSymlinks)
  Pathname.prepend(XToolCocoaPodsWindows::SlashRelativePath)
  Pod::Specification::Consumer.prepend(XToolCocoaPodsWindows::WindowsHermesc)
  Dir.singleton_class.prepend(XToolCocoaPodsWindows::LongPathGlob)
  require 'cocoapods-downloader'
  require 'cocoapods-downloader/remote_file'
  Pod::Downloader::RemoteFile.prepend(XToolCocoaPodsWindows::WindowsTar)
  Pod::Downloader::Cache.singleton_class.prepend(XToolCocoaPodsWindows::CacheLock)
  Pod::Downloader::Cache.prepend(XToolCocoaPodsWindows::CacheCopy)
  Pod::Generator::EmbedFrameworksScript.prepend(XToolCocoaPodsWindows::ScriptTools)
  Pod::Generator::CopyXCFrameworksScript.prepend(XToolCocoaPodsWindows::ScriptTools)
  Pod::Generator::CopyResourcesScript.prepend(XToolCocoaPodsWindows::ScriptTools)
end
