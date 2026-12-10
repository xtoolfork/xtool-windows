// Preloaded (NODE_OPTIONS=--require) into node processes that CocoaPods runs on Windows.
// React Native's codegen splices path.relative() results into shell script phases
// ("$ROOT/${relative}"), where sh eats the backslashes of "..\node_modules\react-native".
// Node and Windows accept forward slashes, so hand out those.
const path = require('path');
const relative = path.relative;
path.relative = function (from, to) {
  return relative.call(this, from, to).replace(/\\/g, '/');
};
