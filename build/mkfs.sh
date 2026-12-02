#!/usr/bin/sh

TEMP_DIR="/tmp/helion_mkfs"
OUTFILE=""

mkdir $TEMP_DIR

while [[ $# -gt 0 ]]; do
    case $1 in
	-f)
	    shift
	    IFS='=' read -ra ARG <<< "$1"
	    DEST=$TEMP_DIR/${ARG[0]}
	    SRC=${ARG[1]}
	    mkdir -p $(dirname $DEST)
	    cp -p $SRC $DEST
	    ;;
	-o)
	    shift
	    OUTFILE=$1
	    ;;
    esac

    shift
done

if [ -z $OUTFILE ]; then
    exit 1
fi

PREV=$PWD
cd $TEMP_DIR

DIRS=./*
DIRS=(${DIRS[@]##*/})
tar -cf $PREV/$OUTFILE $DIRS
tar -tvf $PREV/$OUTFILE

cd $PREV

rm -r $TEMP_DIR
