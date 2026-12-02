## A package release URL: `https://<host>/<path>/<tag>/<prefix><hash>.tar.zst`.
##
## The version is the one `X.Y.Z` run of the URL. The text around the run is
## part of the group, so the tags `v1.2.0` and `1.2.0` give two groups. The
## prefix of the file name is part of the group too, so `<hash>.tar.zst` and
## `engine-<hash>.tar.zst` of one release give two groups.
##
## | Item | Rule |
## | --- | --- |
## | Hash | The trailing run of base58 characters (`1`-`9`, `A`-`Z` and `a`-`z` with no `0`, `O`, `I`, `l`) of the last path segment before `.tar.zst`, as roc reads it. It must not be empty. Its length is not checked. |
## | Prefix | All the text of the last path segment before the hash. It is empty, or its last character is not a base58 character: `engine-`, `roc_x_`, `a.b.`, `-`. In `zz<hash>.tar.zst`, `zz` is part of the hash. |
## | Where | The run is searched in all of the URL after the scheme and before the hash, the host and the prefix included. |
## | Dotted number | A longest text of digit groups with one `.` between them: no digit and no `.digit` next to it. `1.2.3.4` and `127.0.0.1` are one dotted number with 4 parts. |
## | Run | A dotted number with exactly 3 parts. A letter or `-` can touch it: `v1.9.0-rc2`, `1.2.3x`, `a.1.2.3`. |
## | Numbers | A part is read as a number: `01.2.3` is version 1.2.3. A part above the `U64` range makes the dotted number not a run. |
PackageUrl :: {
	text : Str,
	form : Str,
	major : U64,
	minor : U64,
	patch : U64,
	prefix : Str,
	hash : Str,
}.{
	is_eq : _

	to_hash : _

	## Reads a release URL. When the URL has more than one fault, the error is
	## the first row that applies, in the order of this table.
	##
	## | Error | When |
	## | --- | --- |
	## | `BadScheme` | The text does not start with `https://` or `http://`. A path entry such as `../util/main.roc` gives this error. |
	## | `NoHash` | The last path segment does not end with `.tar.zst`, or the text before `.tar.zst` does not end with a base58 character. |
	## | `NoVersion` | The URL has no `X.Y.Z` run. |
	## | `ManyVersions` | The URL has two or more `X.Y.Z` runs, also when one of them is `0.0.0`. |
	## | `ZeroVersion` | The run is `0.0.0`. |
	parse : Str -> Try(PackageUrl, [BadScheme, NoHash, NoVersion, ManyVersions, ZeroVersion])
	parse = |text| {
		rest = after_scheme(text)?
		{ prefix: prefix_text, hash: hash_text, cut } = hash_segment(rest)?
		bytes = rest.to_utf8()
		run = match runs(bytes.take_first(cut)) {
			[] => return Err(NoVersion)
			[one] => one
			_ => return Err(ManyVersions)
		}
		if run.major == 0 and run.minor == 0 and run.patch == 0 {
			return Err(ZeroVersion)
		}
		Ok({ text, form: form_of(bytes, run, cut), major: run.major, minor: run.minor, patch: run.patch, prefix: prefix_text, hash: hash_text })
	}

	## The URL text, as `parse` got it.
	to_str : PackageUrl -> Str
	to_str = |url| url.text

	## The three numbers of the `X.Y.Z` run.
	version : PackageUrl -> { major : U64, minor : U64, patch : U64 }
	version = |url| { major: url.major, minor: url.minor, patch: url.patch }

	## The trailing base58 run of the last path segment before `.tar.zst`:
	## `AEVCB1...` for `engine-AEVCB1....tar.zst`.
	hash : PackageUrl -> Str
	hash = |url| url.hash

	## The text of the last path segment before the hash: `engine-` for
	## `engine-<hash>.tar.zst`, empty for `<hash>.tar.zst`.
	prefix : PackageUrl -> Str
	prefix = |url| url.prefix

	## The URL with no scheme, `{v}` in place of the run, and no hash. The
	## prefix stays: `github.com/roc-lang/unicode/releases/download/{v}/` or
	## `github.com/o/r/releases/download/{v}/engine-`.
	url_form : PackageUrl -> Str
	url_form = |url| url.form

	## The major (`4` for `4.2.0`), or `0.minor` below 1.0 (`0.25` for `0.25.1`).
	series : PackageUrl -> Str
	series = |url| if (url.major >= 1) url.major.to_str() else "0.${url.minor.to_str()}"

	## The group key: the URL form and the series. Two URLs are the same
	## package to Roc when their groups are equal.
	group : PackageUrl -> { form : Str, series : Str }
	group = |url| { form: url.form, series: url.series() }
}

## A dotted number with 3 parts: its byte range in the text after the scheme, and its parts.
Run : { start : U64, end : U64, major : U64, minor : U64, patch : U64 }

## The text after `https://` or `http://`.
after_scheme : Str -> Try(Str, [BadScheme])
after_scheme = |text|
	if text.starts_with("https://") {
		Ok(text.drop_prefix("https://"))
	} else if text.starts_with("http://") {
		Ok(text.drop_prefix("http://"))
	} else {
		Err(BadScheme)
	}

## The last path segment `<prefix><hash>.tar.zst`: the prefix, the hash, and
## the byte index of the hash in the text after the scheme.
hash_segment : Str -> Try({ prefix : Str, hash : Str, cut : U64 }, [NoHash])
hash_segment = |rest| match rest.split_last("/") {
	Ok({ before, after }) if after.ends_with(".tar.zst") => {
		stem = after.drop_suffix(".tar.zst").to_utf8()
		start = hash_start(stem)
		if start == stem.len() {
			Err(NoHash)
		} else {
			Ok({
				prefix: Str.from_utf8_lossy(stem.take_first(start)),
				hash: Str.from_utf8_lossy(stem.drop_first(start)),
				cut: before.count_utf8_bytes() + 1 + start,
			})
		}
	}

	_ => Err(NoHash)
}

## The index of the first byte of the trailing base58 run.
hash_start : List(U8) -> U64
hash_start = |stem| {
	var $i = stem.len()
	while $i > 0 and is_base58(at(stem, $i - 1)) {
		$i = $i - 1
	}
	$i
}

## A character of the Bitcoin base58 alphabet: no `0`, `O`, `I` or `l`.
is_base58 : U8 -> Bool
is_base58 = |b| [('1', '9'), ('A', 'H'), ('J', 'N'), ('P', 'Z'), ('a', 'k'), ('m', 'z')].any(|r| b >= r.0 and b <= r.1)

## The URL form: the text up to the hash, with `{v}` in place of the run.
form_of : List(U8), Run, U64 -> Str
form_of = |bytes, run, cut| {
	before = bytes.take_first(run.start)
	after = bytes.sublist({ start: run.end, len: cut - run.end })
	Str.from_utf8_lossy(before.concat("{v}".to_utf8()).concat(after))
}

is_digit : U8 -> Bool
is_digit = |b| b >= '0' and b <= '9'

## The byte at an index, or 0 after the end.
at : List(U8), U64 -> U8
at = |bytes, i| bytes.get(i) ?? 0

## The number with one more digit at its end.
push_digit : U64, U64 -> Try(U64, [Overflow])
push_digit = |value, digit| value.times_try(10)?.plus_try(digit)

## The value of the digit group at `start`, its end, and `Bool.False` when it is above the U64 range.
digits : List(U8), U64 -> { value : U64, end : U64, fits : Bool }
digits = |bytes, start| {
	var $i = start
	var $value = 0
	var $fits = Bool.True
	while is_digit(at(bytes, $i)) {
		digit = (at(bytes, $i) - '0').to_u64()
		match push_digit($value, digit) {
			Ok(v) => {
				$value = v
			}

			Err(_) => {
				$fits = Bool.False
			}
		}
		$i = $i + 1
	}
	{ value: $value, end: $i, fits: $fits }
}

## The longest dotted number at `start`: digit groups with one `.` between them.
dotted : List(U8), U64 -> { parts : List(U64), end : U64, fits : Bool }
dotted = |bytes, start| {
	first = digits(bytes, start)
	var $parts = [first.value]
	var $end = first.end
	var $fits = first.fits
	while at(bytes, $end) == '.' and is_digit(at(bytes, $end + 1)) {
		next = digits(bytes, $end + 1)
		$parts = $parts.append(next.value)
		$end = next.end
		$fits = $fits and next.fits
	}
	{ parts: $parts, end: $end, fits: $fits }
}

## Each dotted number with exactly 3 parts that are all in the U64 range.
runs : List(U8) -> List(Run)
runs = |bytes| {
	var $found = []
	var $i = 0
	while $i < bytes.len() {
		if is_digit(at(bytes, $i)) {
			number = dotted(bytes, $i)
			match number.parts {
				[major, minor, patch] if number.fits => {
					$found = $found.append({ start: $i, end: number.end, major, minor, patch })
				}

				_ => {}
			}
			$i = number.end
		} else {
			$i = $i + 1
		}
	}
	$found
}
