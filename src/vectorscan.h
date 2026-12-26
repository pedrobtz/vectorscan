#ifndef VECTORSCAN_H
#define VECTORSCAN_H

#include <Rinternals.h>
#include <stddef.h>

/* src/utf8.c */
size_t vctrsn_utf8_invalid_at(const unsigned char *s, size_t n);
SEXP vctrsn_prepare_subjects(SEXP x, SEXP check, SEXP arg);

#endif
