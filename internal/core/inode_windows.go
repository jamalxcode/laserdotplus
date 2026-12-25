package core

import "os"

// fileInode: Windows file IDs need the file opened; 0 means not known.
func fileInode(os.FileInfo) uint64 { return 0 }
