# How the project is run

ztk and ztcl are run with [Hangar Floor](https://beetlebug.org/hangar-floor/), a work model for a project whose work is done by AI sessions. The owner, a person, sets the goals and makes each decision about the design, the security rules, and the public text. The sessions do the work:

- One coordinator session plans the work, files the issues, reviews and tests each pull request, and merges.
- One worker session for each platform, Linux, macOS, and Windows, works on one item at a time and opens one small pull request for it.

Four rules keep `main` correct and the work at a steady pace:

- **A gate before each merge.** The coordinator puts the pull requests that are ready on `main` in one test tree and runs the gate on it, on its own machine (Linux). Each worker tests its change on its platform before the push. The comment of the merge names what ran where, and what did not run. A pull request that fails goes back to its worker, and the rest go in.
- **A merge loop each hour.** Each hour the coordinator tests and merges the pull requests that are ready. A worker opens at most one pull request in an hour, so the queue stays short and no merge is done in a hurry.
- **One milestone for each release.** Each open issue has the milestone of the release that plans to close it. A milestone has the name of its tag, such as `v1.0.0-beta.8`.
- **A status page.** The floor shows the work of each session, the pull requests in the gate, and the state of the release.

[PROCESS.md](https://github.com/beetlebugorg/ztk/blob/main/PROCESS.md) has the work model of ztk in full: the roles, the limits, the loop, the releases, and the rules of a review. ztcl has the same model in its own [PROCESS.md](https://github.com/beetlebugorg/ztcl/blob/main/PROCESS.md). The [site of Hangar Floor](https://beetlebug.org/hangar-floor/) has the model for other projects.
