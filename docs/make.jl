using Documenter
using KalshiTools

DocMeta.setdocmeta!(KalshiTools, :DocTestSetup, :(using KalshiTools); recursive = true)

# The repository that hosts this package, and the address where GitHub Pages serves the
# built docs. Change the two together if the package moves.
const GITHUB_REPO = "github.com/varnerlab/kalshi-tools-package"
const CANONICAL_URL = "https://varnerlab.org/kalshi-tools-package"

makedocs(;
    modules  = [KalshiTools],
    sitename = "KalshiTools.jl",
    authors  = "Jeffrey D Varner",
    repo     = "$(GITHUB_REPO).git",
    format   = Documenter.HTML(;
        prettyurls = get(ENV, "CI", "false") == "true",
        canonical  = CANONICAL_URL,
        edit_link  = "main",
        assets     = String[],
        repolink   = "https://$(GITHUB_REPO)",
    ),
    pages = [
        "Home"      => "index.md",
        "Guide"     => "guide.md",
        "Reference" => "reference.md",
        "Internals" => "internals.md",
    ],
    checkdocs = :all,
)

deploydocs(;
    repo         = "$(GITHUB_REPO).git",
    devbranch    = "main",
    push_preview = true,
)
