#ifndef VECTORSCAN_H
#define VECTORSCAN_H

#include <Rinternals.h>
#include <stddef.h>

#include "core.h"

/* src/utf8.c */
SEXP vctrsn_prepare_subjects(SEXP x, SEXP check, SEXP arg);

#endif
