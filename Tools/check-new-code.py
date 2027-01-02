#!/usr/bin/env python3
import collections
import datetime
import io
import os
import re
import subprocess
import sys
import tokenize

USAGE = """usage: Tools/check-new-code.py [BASE [COMMIT]]

Fails when the code has a comment that BASE does not have, an old comment with a new word in it,
one more SwiftUI animation that never ends, or a macOS permission handled outside Mentra/Core/Permissions.
BASE is where the branch left it, origin/main by default. COMMIT is the files on disk by default."""

COMMENT_ADVICE = """
This project takes no new comment and no TO-DO in code, and no new word in an old comment.
Say it in the name of the type, the function or the test, or put the reason in ARCHITECTURE.md.
If your change made an old comment false, delete it or cut the false part.
A comment that a tool has to read needs the owner's yes. Then write it as:
  owner-approved: <why the tool needs it>, until <YYYY-MM-DD>, by <name>"""

ANIMATION_ADVICE = """
SwiftUI draws the whole island again for every frame of this. One such mark took 10% of a core in 1.4.0.
For a mark that moves in a loop, use .loopedByWindowServer(_:) from Mentra/Island/WindowServerLoop.swift.
For the song's position, use SongClock from Mentra/Features/NowPlaying/NowPlayingViews.swift.
An animation that leaves the screen within seconds needs the owner's yes. Then end its line with:
  // owner-approved: <why it ends>, until <YYYY-MM-DD>, by <name>"""

PERMISSION_ADVICE = """
Every macOS permission looks and works the same in Mentra, so this code belongs to one place.
Declare the permission as one Permission in Mentra/Core/Permissions/KnownPermissions.swift.
Show it with PermissionRow(.name). Outside Settings, use PermissionButton(.name).
Read it with Permission.name.isAllowed each time you need it, and never keep the answer in a property.
Ask with Permission.name.allow(), and observe Permissions.didRefresh to hear of a change.
A line that is not about a macOS permission needs the owner's yes. Then end it with:
  // owner-approved: <what it is about>, until <YYYY-MM-DD>, by <name>"""

PERMISSIONS = "Mentra/Core/Permissions/"

PERMISSION_CODE = re.compile(
    r"\bauthorizationStatus\b|\brequest(?:Access\(\s*(?:for:|to:|$)|FullAccessTo|WriteOnlyAccess|RecordPermission|\w*Authorization\b)|"
    r"\brecordPermission\b|\bCB\w*Manager\.authorization\b|\bCLServiceSession\(|"
    r"\b(?:Music|CBManager|Recognizer)Authorization\b|\bAXIsProcessTrusted|\bkAXTrustedCheck|\bCG(?:Request|Preflight)\w+Access\b|"
    r"\bIOHID(?:Request|Check)Access\b|\bTCCAccess|\bkTCCService|\bAEDeterminePermission|\bPrivacy_[A-Z][a-z]|"
    r"\"(?:Not )?(?:Allowed|Granted|Authorized)\"|\"Denied\"|\"(?:Allow|Grant) ?[^\"]*…\"")

ENDLESS_ANIMATION = re.compile(r"\bTimelineView\(\s*\.animation\b|\.repeatForever\(|\.phaseAnimator\((?!.*\btrigger:)|"
                               r"\.symbolEffect\(\s*\.(?:breathe|pulse|variableColor|rotate|wiggle|bounce)\b(?!.*\bvalue:)")

APPROVAL = re.compile(r"owner-approved: .{10,}?, until (\d{4}-\d{2}-\d{2}), by \w")
MARKERS = re.compile(r"^\s*(?://+|/\*+|\*+/|\*+|#+)|\*+/\s*$")
C_TOKEN = re.compile(r'//[^\n]*|/\*|(#*)("""|")|(#+)/|\'(?:\\.|[^\'\\\n])+\'')
SHELL_HEREDOC = re.compile(r"<<-?[ \t]*(['\"]?)([A-Za-z_]\w*)\1")

Line = collections.namedtuple("Line", "path number text")


def git(*arguments, expected=(0,)):
    done = subprocess.run(["git", *arguments], capture_output=True)
    if done.returncode not in expected:
        stop(done.stderr.decode(errors="replace").strip())
    return done.stdout.decode(errors="replace")


def stop(problem):
    print(f"Tools/check-new-code.py: {problem}", file=sys.stderr)
    sys.exit(2)


def end_of_string(text, position, hashes, quote):
    ends = re.escape(quote + hashes) + ("" if quote == '"""' else r"|\n")
    token = re.compile(r"\\" + hashes + r"(\(|.)|" + ends, re.S)
    while True:
        found = token.search(text, position)
        if not found:
            return len(text)
        if found.group(1) is None:
            return found.start() if found.group() == "\n" else found.end()
        position = end_of_interpolation(text, found.end()) if found.group(1) == "(" else found.end()


def end_of_interpolation(text, position):
    depth = 1
    while depth:
        found = re.compile(r'(#*)("""|")|[()]').search(text, position)
        if not found:
            return len(text)
        if found.group(2):
            position = end_of_string(text, found.end(), found.group(1), found.group(2))
        else:
            depth += 1 if found.group() == "(" else -1
            position = found.end()
    return position


def end_of_block_comment(text, position):
    depth = 1
    while depth:
        found = re.compile(r"/\*|\*/").search(text, position)
        if not found:
            return len(text)
        depth += 1 if found.group() == "/*" else -1
        position = found.end()
    return position


def c_family_comments(text):
    position = 0
    while True:
        found = C_TOKEN.search(text, position)
        if not found:
            return
        position = found.end()
        if found.group().startswith("//"):
            yield found.start(), found.group()
        elif found.group() == "/*":
            position = end_of_block_comment(text, position)
            yield found.start(), text[found.start():position]
        elif found.group(2):
            position = end_of_string(text, position, found.group(1), found.group(2))
        elif found.group(3):
            end = text.find("/" + found.group(3), position)
            position = len(text) if end < 0 else end + 1 + len(found.group(3))


def shell_comments(text):
    states, heredocs, position = ["code"], [], 0
    while position < len(text):
        state, character = states[-1], text[position]
        if state == "single":
            if character == "'":
                states.pop()
        elif character == "\\":
            position += 1
        elif state == "double" and character == '"':
            states.pop()
        elif text.startswith("$(", position):
            states.append("parenthesis")
            position += 1
        elif text.startswith("${", position):
            states.append("brace")
            position += 1
        elif state == "double":
            pass
        elif character == "'":
            states.append("single")
        elif character == '"':
            states.append("double")
        elif state == "brace":
            if character == "}":
                states.pop()
        elif character == "(":
            states.append("parenthesis")
        elif character == ")" and state == "parenthesis":
            states.pop()
        elif character == "#" and (position == 0 or text[position - 1] in " \t\n;"):
            end = text.find("\n", position)
            end = len(text) if end < 0 else end
            yield position, text[position:end]
            position = end - 1
        elif text.startswith("<<", position) and not text.startswith("<<<", position):
            found = SHELL_HEREDOC.match(text, position)
            if found:
                heredocs.append(found.group(2))
                position = found.end() - 1
        elif text.startswith("<<<", position):
            position += 2
        elif character == "\n" and heredocs:
            found = re.compile(r"^[ \t]*" + heredocs.pop(0) + r"[ \t]*$", re.M).search(text, position + 1)
            position = (found.end() if found else len(text)) - 1
            if heredocs:
                continue
        position += 1


def python_comments(text):
    starts = [0]
    for line in text.split("\n"):
        starts.append(starts[-1] + len(line) + 1)
    try:
        tokens = list(tokenize.generate_tokens(io.StringIO(text).readline))
    except (tokenize.TokenError, SyntaxError):
        yield from hash_comments(text)
        return
    for token in tokens:
        if token.type == tokenize.COMMENT:
            yield starts[token.start[0] - 1] + token.start[1], token.string


def hash_comments(text):
    for found in re.finditer(r"^[ \t]*(#[^\n]*)", text, re.M):
        yield found.start(1), found.group(1)


def yaml_comments(text):
    for found in re.finditer(r"^((?:[^'\"#\n]|'[^'\n]*'|\"[^\"\n]*\"|(?<=\S)#)*)(?<!\S)(#[^\n]*)", text, re.M):
        yield found.start(2), found.group(2)


READERS = {".swift": c_family_comments, ".m": c_family_comments, ".mm": c_family_comments, ".h": c_family_comments,
           ".c": c_family_comments, ".metal": c_family_comments, ".sh": shell_comments, ".py": python_comments,
           ".pl": hash_comments, ".yml": yaml_comments, ".yaml": yaml_comments}


def reader_for(path, text):
    extension = os.path.splitext(path)[1]
    if extension in READERS:
        return READERS[extension]
    return shell_comments if re.match(r"#!.*\b(?:z|ba)?sh\b", text) else None


def comment_blocks(path, text):
    read = reader_for(path, text)
    blocks, last = [], None
    for start, comment in read(text) if read else ():
        if start == 0 and comment.startswith("#!"):
            continue
        number = text.count("\n", 0, start) + 1
        lines = [Line(path, number + offset, " ".join(MARKERS.sub("", part).split()))
                 for offset, part in enumerate(comment.split("\n"))]
        stands_alone = not text[text.rfind("\n", 0, start) + 1:start].strip()
        if stands_alone and last == number - 1:
            blocks[-1].extend(lines)
        else:
            blocks.append(lines)
        last = lines[-1].number if stands_alone else None
    return blocks


def words(lines):
    return collections.Counter(word for line in lines for word in re.findall(r"\w+", line.text.lower()))


def unmatched(blocks, texts):
    texts, rest = collections.Counter(texts), []
    for block in blocks:
        kept = []
        for line in block:
            if texts[line.text]:
                texts[line.text] -= 1
            else:
                kept.append(line)
        if kept:
            rest.append(kept)
    return rest


def new_comments(old, new):
    old_texts, new_texts = ([line.text for block in blocks for line in block] for blocks in (old, new))
    sources = [words(block) for block in unmatched(old, new_texts)]
    for block in unmatched(new, old_texts):
        wanted = words(block)
        source = next((have for have in sources if not wanted - have), None)
        if source is None:
            yield block
        else:
            source.subtract(wanted)


def lines_with(pattern, path, text):
    if not (path.startswith("Mentra/") and path.endswith(".swift")):
        return []
    return [[Line(path, number, " ".join(line.split()))] for number, line in enumerate(text.split("\n"), 1) if pattern.search(line)]


def endless_animations(path, text):
    return lines_with(ENDLESS_ANIMATION, path, text)


def scattered_permissions(path, text):
    return [] if path.startswith(PERMISSIONS) else lines_with(PERMISSION_CODE, path, text)


def new_lines(old, new):
    return unmatched(new, [line.text for [line] in old])


def new_animations(old, new):
    growth = collections.Counter(line.path for [line] in new)
    growth.subtract(line.path for [line] in old)
    return [block for block in unmatched(new, [line.text for [line] in old]) if growth[block[0].path] > 0]


def approval_is_missing(line):
    return not APPROVAL.search(line.text)


def approval_ran_out(line):
    found = APPROVAL.search(line.text)
    return bool(found) and found.group(1) < datetime.date.today().isoformat()


def changed_paths(base, commit):
    fields = git("diff", "--no-renames", "--name-status", "-z", base, *([commit] if commit else [])).split("\0")
    kinds = dict(zip(fields[1::2], fields[::2]))
    if not commit:
        kinds.update(dict.fromkeys(filter(None, git("ls-files", "-z", "--others", "--exclude-standard").split("\0")), "A"))
    return [path for path in kinds if kinds[path] != "A"], [path for path in kinds if kinds[path] != "D"]


def read_file(path, commit):
    if commit:
        return git("show", f"{commit}:{path}")
    with open(path, encoding="utf-8", errors="replace") as file:
        return file.read()


def problems(base, commit):
    before, now = changed_paths(base, commit)
    before = {path: read_file(path, base) for path in before}
    now = {path: read_file(path, commit) for path in now if commit or os.path.isfile(path)}

    def additions(read, compare):
        old, new = ([block for path in files for block in read(path, files[path])] for files in (before, now))
        return [line for block in compare(old, new) for line in block if approval_is_missing(line)]

    for line in additions(comment_blocks, new_comments):
        yield line, "new or reworded comment", COMMENT_ADVICE
    for line in additions(endless_animations, new_animations):
        yield line, "SwiftUI animation that never ends", ANIMATION_ADVICE
    for line in additions(scattered_permissions, new_lines):
        yield line, "permission handled outside Core/Permissions", PERMISSION_ADVICE

    where = [commit] if commit else ["--untracked"]
    approved = git("grep", "-lz", "-e", "owner-approved:", *where, expected=(0, 1)).split("\0")
    for path in (name.split(":", 1)[1] if commit else name for name in filter(None, approved)):
        for block in comment_blocks(path, read_file(path, commit)):
            for line in filter(approval_ran_out, block):
                yield line, "approval ran out", "\nAsk the owner for a new date, or remove what the line allows."


def main():
    arguments = sys.argv[1:]
    if len(arguments) > 2 or any(argument.startswith("-") for argument in arguments):
        stop(USAGE)
    base = arguments[0] if arguments else "origin/main"
    commit = arguments[1] if len(arguments) == 2 else None
    if not arguments and not git("rev-parse", "--verify", "--quiet", base, expected=(0, 1, 128)):
        print("Tools/check-new-code.py: no origin/main to compare with, so nothing was checked", file=sys.stderr)
        return
    os.chdir(git("rev-parse", "--show-toplevel").strip())
    found = sorted(set(problems(git("merge-base", base, commit or "HEAD").strip(), commit)))
    for line, problem, _ in found:
        print(f"{line.path}:{line.number}: error: {problem}: {line.text}")
    if found:
        sys.exit("\n".join(dict.fromkeys(advice for _, _, advice in found)))


main()
