"""
### Arguments
Supply the path to a recorder folder.

### Returns
The result is nothing when the required files are present.

### Throws
An ArgumentError names the missing entry or the correct loader.
"""
function _check_recording(path::AbstractString)

    # Identify the folder before looking for hourly files -
    if !isdir(path)
        throw(ArgumentError("no folder at $path"))
    elseif isfile(joinpath(path, "download.json"))
        throw(ArgumentError("this folder holds a Kalshi download. Please use load(KalshiDownload, path)"))
    elseif isempty(_datafiles(path))
        throw(ArgumentError("no recorder data files in $(joinpath(path, "data"))"))
    elseif !isfile(joinpath(path, "events.jsonl"))
        throw(ArgumentError("no events.jsonl in $path"))
    end
    return nothing
end

"""
### Arguments
Supply the recorder folder containing the data directory.

### Returns
File paths follow UTC hour, numeric part and label order.

### Throws
A filesystem error reports an unreadable directory.
"""
function _datafiles(path::AbstractString)

    # Collect one entry per hour, part and recorder label -
    directory = joinpath(path, "data")
    files = Dict{Tuple{String,Int,String},String}()
    if !isdir(directory)
        return String[]
    end

    # Recognize only hourly files written by the recorder -
    for name in readdir(directory)

        # A plain file takes precedence while gzip writes the archive -
        m = match(r"^(.+)-(\d{4}-\d\d-\d\dT\d\d)(?:-part(\d+))?\.jsonl(\.gz)?$", name)
        file = joinpath(directory, name)
        if isnothing(m) || !isfile(file)
            continue
        end

        # An unsuffixed file is the first part of the hour -
        key = (m[2], parse(Int, something(m[3], "1")), m[1])
        if isnothing(m[4]) || !haskey(files, key)
            files[key] = file
        end
    end
    return [files[key] for key in sort!(collect(keys(files)))]
end

"""
### Arguments
Supply the path to a plain file or gzip archive.

### Returns
The vector contains all readable lines, including an unfinished last line.

### Throws
File errors propagate. A damaged archive emits a warning.
"""
function _lines(file::AbstractString)

    # The recorder can finish compressing a file after the directory listing -
    if !endswith(file, ".gz")
        try
            return readlines(file)
        catch err

            # Retry only a plain file that has been replaced by its archive -
            if isfile(file) || !isfile(file * ".gz")
                rethrow(err)
            end
            file *= ".gz"
        end
    end

    # Keep complete lines even if gzip reports a damaged trailer -
    output = IOBuffer()
    process = run(pipeline(ignorestatus(`gzip -dc -- $file`), stdout = output, stderr = devnull))
    if !success(process)
        @warn "gzip could not read all of $file. Kept the lines before the error."
    end
    return readlines(seekstart(output))
end
