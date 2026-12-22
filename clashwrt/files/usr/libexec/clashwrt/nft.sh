#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
#
# nftables helpers shared by fw.sh, setctl.sh and powerctl.sh. Sourced.

# Whether an nft table exists, from the list of table names. 'nft list table'
# would answer too, but it prints every element of every set in it -- the
# bypass list is thousands of networks -- and the Overview asks every 5 s.
nft_has_table() { nft list tables 2>/dev/null | grep -qxF "table $1"; }
