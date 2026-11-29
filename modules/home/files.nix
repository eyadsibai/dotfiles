# Plain config files from files/<package>/ (and standalone repos in my.repoFiles),
# linked into ~ one by one like `stow --no-folding`: each folder mirrors $HOME, a host
# lists the packages it wants, and a later package wins over an earlier one for the
# same path. Local files/ packages point directly at the dotfiles checkout; standalone
# repos point through ~/.local/state/dotfiles/repos/<name>, which resolves to ~/dev/<name>
# when cloned on this machine (live edit-in-place) or the pinned flake input otherwise.
{
  config,
  lib,
  repoDir,
  ...
}:
let
  devDir = dirOf repoDir;
  reposStateDir = "${config.xdg.stateHome}/dotfiles/repos";

  # Repo-only files inside a package or standalone repository
  ignored = [
    "README.md"
    "CHANGELOG.md"
    "LICENSE"
    "install.sh"
    "ruff.toml"
    ".luacheckrc"
    "tests"
    "examples"
    ".github"
    "packaging"
    ".git"
    ".gitignore"
    ".stow-local-ignore"
    ".ruff_cache"
    "__pycache__"
  ];

  # Every file under dir, as paths relative to it
  walk =
    dir: prefix:
    lib.concatLists (
      lib.mapAttrsToList (
        name: type:
        let
          rel = prefix + name;
        in
        if lib.elem name ignored then
          [ ]
        else if type == "directory" then
          walk (dir + "/${name}") "${rel}/"
        else
          [ rel ]
      ) (builtins.readDir dir)
    );

  linkLocal = package: rel: {
    name = rel;
    value.source = config.lib.file.mkOutOfStoreSymlink "${repoDir}/files/${package}/${rel}";
  };

  linkRepo =
    entry: rel:
    let
      dest = if entry.targetPrefix == "" then rel else "${entry.targetPrefix}/${rel}";
    in
    {
      name = dest;
      value.source = config.lib.file.mkOutOfStoreSymlink "${reposStateDir}/${entry.name}/${rel}";
    };

  repoSubmodule = lib.types.submodule {
    options = {
      name = lib.mkOption {
        type = lib.types.str;
        description = "Repository directory name under ~/dev/ and ~/.local/state/dotfiles/repos/.";
      };
      src = lib.mkOption {
        type = lib.types.path;
        description = "Pinned flake input source tree used to enumerate files and as fallback when not cloned locally.";
      };
      targetPrefix = lib.mkOption {
        type = lib.types.str;
        default = "";
        description = "Optional subdirectory under $HOME to mount root-level plugin repos into.";
      };
    };
  };
in
{
  options = {
    my.files = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [
        "hypr"
        "host-vector"
      ];
      description = "Packages under files/ to link into the home directory, in order of precedence (last wins).";
    };

    my.repoFiles = lib.mkOption {
      type = lib.types.listOf repoSubmodule;
      default = [ ];
      description = "Standalone repositories linked into ~ (live ~/dev/<name> checkout when present, else flake input).";
    };
  };

  config = {
    home.activation.syncExternalRepoRoots = lib.mkIf (config.my.repoFiles != [ ]) (
      lib.hm.dag.entryBefore [ "checkLinkTargets" ] ''
        run mkdir -p ${lib.escapeShellArg reposStateDir}
        ${lib.concatMapStrings (entry: ''
          if [ -d ${lib.escapeShellArg "${devDir}/${entry.name}"} ]; then
            run ln -sfn ${lib.escapeShellArg "${devDir}/${entry.name}"} ${lib.escapeShellArg "${reposStateDir}/${entry.name}"}
          else
            run ln -sfn ${lib.escapeShellArg "${entry.src}"} ${lib.escapeShellArg "${reposStateDir}/${entry.name}"}
          fi
        '') config.my.repoFiles}
      ''
    );

    home.file =
      let
        fromRepos = lib.foldl' (
          acc: entry: acc // lib.listToAttrs (map (linkRepo entry) (walk entry.src ""))
        ) { } config.my.repoFiles;
      in
      lib.foldl' (
        acc: package: acc // lib.listToAttrs (map (linkLocal package) (walk ../../files/${package} ""))
      ) fromRepos config.my.files;
  };
}
