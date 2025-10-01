## Project Echo Development Environment Setup

### Windows Users

The following steps should get your started:

Install Visual Studio 2022 Community Edition [https://visualstudio.microsoft.com/vs/community/] with c++ modules installed

Install Visual Studio Code [https://code.visualstudio.com/]

Install Miniconda [https://docs.conda.io/en/latest/miniconda.html]

In c:\ProgramData\pip\pip.ini add these lines:

```
#
# [global]
extra-index-url = https://download.pytorch.org/whl/cu117

# [install]
trusted-host = download.pytorch.org
```

Check the Project Echo code from github [https://github.com/stephankokkas/Project-Echo]

Open a Miniconda prompt via the start menu

Execute src/Environment.bat (this will take a while to setup a 'dev' conda python based development environment)

In Visual Studio Code, navigate to File->Open Folder

Select the Project-Echo directory you have just checked out above

Create your files e.g. a jupyter notebook file testload.ipynb

Visual Studio Code will automatically detect your file type

Select the 'dev' environment (top right of notebook) and run your notebook!

### MAC Users

Open the src directory in terminal and execute:

```
conda env create -f env_dev_mac.yaml
```

If you do not have anaconda installed it will not work - please ensure anaconda is installed first.
 This doc will help with any issues https://conda.io/projects/conda/en/latest/user-guide/tasks/manage-environments.html


### Linux Users

No instructions at this time.




# Project Echo

Project echo is a bioaccouostic classification tool.


## Setup

We used Python 3.9.9 and [PyTorch](https://pytorch.org/) 1.10.1, but the codebase is expected to be compatible with Python 3.7 or later and recent PyTorch versions. The codebase also depends on a few Python packages like [ffmpeg-python](https://github.com/kkroening/ffmpeg-python) for reading audio files. The following command will pull and install the latest commit from this repository, along with its Python dependencies 

    pip install git+https://github.com/stephankokkas/Project-Echo/tree/SK-PIP-Package-with-new-main/project-echo-package.git

To update the package to the latest version of this repository, please run:

    pip install --upgrade --no-deps --force-reinstall git+https://github.com/stephankokkas/Project-Echo/tree/SK-PIP-Package-with-new-main/project-echo-package.git

It also requires the command-line tool [`ffmpeg`](https://ffmpeg.org/) to be installed on your system, which is available from most package managers:

```bash
# on Ubuntu or Debian
sudo apt update && sudo apt install ffmpeg

# on Arch Linux
sudo pacman -S ffmpeg

# on MacOS using Homebrew (https://brew.sh/)
brew install ffmpeg

# on Windows using Chocolatey (https://chocolatey.org/)
choco install ffmpeg

# on Windows using Scoop (https://scoop.sh/)
scoop install ffmpeg
```

## Command-line usage

Not yet implemented


## Python usage

Transcription can also be performed within Python: 

```python
import project_echo

model = echo.load_model("base")
result = model.predict("audio.mp3")
```

## Deploying on GKE with GPUs (summary)

This project can run in Google Kubernetes Engine (GKE) with NVIDIA GPUs. High level steps we used:

- Create a regional GKE cluster in a GPU-capable region (we used australia-southeast1) and add a GPU node pool (e.g., T4, n1-standard-4) with autoscaling.
- Install NVIDIA components in-cluster:
    - NVIDIA device plugin:
        - Apply DaemonSet: https://raw.githubusercontent.com/NVIDIA/k8s-device-plugin/v0.16.2/deployments/static/nvidia-device-plugin.yml
    - NVIDIA drivers for Container-Optimized OS (COS) nodes:
        - Apply DaemonSet (preloaded variant): use a COS GPU installer manifest compatible with your GKE version. Example used in this repo: `infra/k8s/gpu/nvidia-driver-installer-cos.yaml`.
- Schedule a small GPU test job to trigger autoscaling and validate drivers with `nvidia-smi`.

Quick smoke test
- After installing the device plugin and driver installer, apply the manifest at `infra/k8s/gpu/gpu-smoke-job.yaml`.
- Check Job logs for a successful `nvidia-smi` output.

Notes
- GKE server version we validated: v1.33.x (standard channel). GPU node pool image type: COS_CONTAINERD.
- Some GCP billing tiers (Free Tier) do not allow provisioning non-TPU accelerators. If scale-up events show messages like “Your billing account is currently in the free tier where non-TPU accelerators are not available,” upgrade the billing account to proceed. See: https://cloud.google.com/free/docs/gcp-free-tier#how-to-upgrade

