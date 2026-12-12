<!-- area: Platforms -->
- **`ztk bundle --bonjour TYPE` lets an iOS app browse a DNS-SD type (#2214).** The bundle writes the type into `NSBonjourServices` of `Info.plist`, with `NSLocalNetworkUsageDescription`, and gives the type to `ztcl::device services`. A bad type, such as `http._tcp` with no underscore, is an error.
