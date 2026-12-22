class RexChess < Formula
  desc "Chess in a Rex pane, for two players or against Stockfish"
  homepage "https://github.com/CiaranMcDonnell/rex-chess"
  url "https://github.com/CiaranMcDonnell/rex-chess.git", tag: "v1.0.1"
  head "https://github.com/CiaranMcDonnell/rex-chess.git", branch: "main"

  depends_on "stockfish"

  def install
    pkgshare.install "chess", "install.sh"
    # The "opt" path stays the same across upgrades, so the link it makes does too.
    (bin/"rex-chess").write <<~SH
      #!/bin/sh
      exec sh "#{opt_pkgshare}/install.sh" "$@"
    SH
  end

  def caveats
    <<~EOS
      To add chess to your Rex config, run:
        rex-chess

      After an upgrade, run: rex config reload
      Before uninstalling, run: rex-chess --uninstall
    EOS
  end

  test do
    ENV["XDG_CONFIG_HOME"] = testpath
    system bin/"rex-chess"
    assert_path_exists testpath/"rex/chess/block.lua"
    assert_match 'require("chess").setup{}', (testpath/"rex/init.lua").read
  end
end
