// The crate shipped inside the kserve addon. Users write kserve/<line>/<name>.
crate:   "kserve"
version: "1.0.0"

// The addon places itself with two topology policies; the crate's runtime objects follow the models, not the hub's
// resource tree rules.
runtimeClusters: fromPolicy: "deploy-kserve"
